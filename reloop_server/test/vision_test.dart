import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:reloop_server/src/fallback.dart';
import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';
import '../tool/evaluate.dart' as evaluation;

const result = {
  'materialCategory': 'Plastic',
  'listingTitle': 'Bottle',
  'probableSubtype': 'Bottle',
  'visibleCondition': 'Crushed',
  'description': 'One crushed bottle',
  'suggestedRecoveryMethods': ['Separate by resin code'],
};
final photo = {
  'image': base64Encode(img.encodePng(img.Image(width: 900, height: 420))),
  'mime': 'image/png',
};
http.Response completion() => http.Response(
  jsonEncode({
    'choices': [
      {
        'message': {'content': jsonEncode(result)},
      },
    ],
  }),
  200,
);
void main() {
  test('split audit excludes duplicate training and evaluation content', () {
    final audit = evaluation.auditSplit({
      'metal1.jpg': 'a',
      'glass2.jpg': 'a',
      'plastic6.jpg': 'b',
      'paper11.jpg': 'b',
      'cardboard1.jpg': 'c',
      'metal3.jpg': 'd',
    });
    expect(audit.clean, ['cardboard1.jpg']);
    expect(audit.crossSplit, ['metal1.jpg']);
    expect(
      audit.repeatedTest,
      unorderedEquals(['plastic6.jpg', 'paper11.jpg']),
    );
  });
  test('evaluation separates accuracy, recall, coverage and confusion', () {
    final summary = evaluation.summarize([
      (actual: 'Glass', predicted: 'Glass', us: 1000),
      (actual: 'Glass', predicted: 'Metal', us: 2000),
      (actual: 'Glass', predicted: 'Unknown', us: 3000),
    ]);
    expect(summary['acceptedAccuracy'], .5);
    expect(summary['recall'], 1 / 3);
    expect(summary['coverage'], 2 / 3);
    expect(summary['p95Ms'], 3);
    expect(summary['predictions']['Unknown'], 1);
    expect(summary['predictions']['Metal'], 1);
  });
  final paths = Platform.environment['RELOOP_VISION_CHECK_JPEGS'];
  if (paths != null) {
    test(
      'explicit real-photo check: report actual source and classification',
      () async {
        final key = Platform.environment['NVIDIA_API_KEY'];
        for (final path in paths.split(';')) {
          final watch = Stopwatch()..start();
          final scan = await scanPhoto(
            {
              'mime': 'image/jpeg',
              'image': base64Encode(File(path).readAsBytesSync()),
            },
            key,
            environment: {},
          );
          print(
            '${File(path).uri.pathSegments.last}: ${scan['source']} ${scan['materialCategory']} ${watch.elapsedMilliseconds}ms',
          );
          expect(scan['suggestedRecoveryMethods'], isNotEmpty);
          expect(scan['description'].length, lessThanOrEqualTo(240));
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
  test(
    'an auth denial suppresses further scans until credential rotation',
    () async {
      var calls = 0;
      Future<J> send(String credential) => scanPhoto(
        photo,
        credential,
        environment: {},
        clientFactory: () => MockClient((_) async {
          calls++;
          return calls == 1 ? http.Response('', 401) : completion();
        }),
      );
      expect((await send('denied'))['source'], 'ReLoop classifier');
      expect((await send('denied'))['source'], 'ReLoop classifier');
      expect(calls, 1);
      expect((await send('rotated'))['source'], 'NVIDIA Nemotron');
      expect(calls, 2);
    },
  );
  test(
    'one half-open probe, failed probes reopen and Unknown resets',
    () async {
      var now = Duration.zero;
      final breaker = VisionCircuitBreaker(elapsed: () => now);
      final pending = Completer<http.Response>();
      final entered = Completer<void>();
      var calls = 0;
      Future<J> send() => scanPhoto(
        photo,
        'test',
        environment: {},
        circuitBreaker: breaker,
        clientFactory: () => MockClient((_) async {
          calls++;
          if (calls == 1) return http.Response('', 429);
          if (calls == 2) {
            entered.complete();
            return pending.future;
          }
          if (calls == 3)
            return http.Response(
              completion().body.replaceAll('Plastic', 'Unknown'),
              200,
            );
          return completion();
        }),
      );
      expect((await send())['source'], 'ReLoop classifier');
      now = const Duration(seconds: 59);
      expect((await send())['source'], 'ReLoop classifier');
      expect(calls, 1);
      now = const Duration(minutes: 1);
      final probe = send();
      await entered.future;
      expect((await send())['source'], 'ReLoop classifier');
      expect(calls, 2);
      pending.complete(http.Response('', 503));
      expect((await probe)['source'], 'ReLoop classifier');
      expect((await send())['source'], 'ReLoop classifier');
      expect(calls, 2);
      now = const Duration(minutes: 2);
      final unknown = await send();
      expect(unknown['source'], 'NVIDIA Nemotron');
      expect(unknown['materialCategory'], 'Unknown');
      expect((await send())['materialCategory'], 'Plastic');
      expect(calls, 4);
    },
  );
  test(
    'same-key models skip 401 until the bounded auth cooldown ends',
    () async {
      var now = Duration.zero;
      final breaker = VisionCircuitBreaker(elapsed: () => now);
      var calls = 0;
      Future<J> send() => scanPhoto(
        photo,
        'test',
        circuitBreaker: breaker,
        environment: {'NVIDIA_VERIFIED_VISION_MODEL': 'other'},
        clientFactory: () => MockClient((_) async {
          calls++;
          return calls == 1 ? http.Response('', 401) : completion();
        }),
      );
      expect((await send())['source'], 'ReLoop classifier');
      now = const Duration(seconds: 299);
      expect((await send())['source'], 'ReLoop classifier');
      expect(calls, 1);
      now = const Duration(minutes: 5);
      expect((await send())['source'], 'NVIDIA Nemotron');
      expect(calls, 2);
    },
  );
  test('repeated 5xx opens only the failing model', () async {
    var calls = 0;
    final breaker = VisionCircuitBreaker();
    Future<J> send({bool alt = false}) => scanPhoto(
      photo,
      'test',
      circuitBreaker: breaker,
      environment: {if (alt) 'NVIDIA_VERIFIED_VISION_MODEL': 'alternate'},
      clientFactory: () => MockClient((request) async {
        calls++;
        return jsonDecode(request.body)['model'] == 'alternate'
            ? completion()
            : http.Response('', 503);
      }),
    );
    expect((await send())['source'], 'ReLoop classifier');
    expect((await send())['source'], 'ReLoop classifier');
    expect(calls, 2);
    expect((await send(alt: true))['source'], 'NVIDIA alternate');
    expect(calls, 3);
  });
  test(
    'integer feature counts preserve zero variance and signed differences',
    () {
      final flat = img.Image(width: 64, height: 64)
        ..clear(img.ColorRgb8(0, 255, 1));
      final values = features(flat);
      expect(values, hasLength(150));
      for (final offset in [0, 50, 100]) {
        expect(values.sublist(offset + 15, offset + 20), [
          -255,
          0,
          -255,
          -255,
          -255,
        ]);
        expect(values[offset + 35], 256 / 3);
        expect(values[offset + 36], 0);
      }
      for (var y = 0; y < 64; y++) {
        for (var x = 0; x < 32; x++) {
          flat.setPixelRgb(x, y, 255, 0, 255);
        }
      }
      final split = features(flat);
      expect(split.sublist(0, 5), [127.5, 127.5, 0, 127.5, 255]);
      expect(split[40], 0);
      expect(split[45], closeTo((510 - 256) / (3 * 63), 1e-10));
    },
  );
  test('hidden RGB values never survive transparent PNG decoding', () {
    final hidden = img.Image(width: 64, height: 64, numChannels: 4)
      ..clear(img.ColorRgba8(255, 0, 0, 0));
    final pixel = decodePhoto(img.encodePng(hidden)).getPixel(0, 0);
    expect(pixel.g, 255);
    expect(pixel.a, 255);
  });
  test('an explicit minimal abstention is respected', () {
    expect(
      parseScan('{"materialCategory":"Unknown"}')['materialCategory'],
      'Unknown',
    );
  });
  test(
    'retry a transient server error once but never replay an auth failure',
    () async {
      for (final status in [500, 503, 401]) {
        var hits = 0;
        final scan = await scanPhoto(
          photo,
          'test',
          environment: {},
          circuitBreaker: VisionCircuitBreaker(),
          clientFactory: () => MockClient((req) async {
            hits++;
            return hits == 1 ? http.Response('', status) : completion();
          }),
        );
        expect(hits, status == 401 ? 1 : 2);
        expect(
          scan['source'],
          status == 401 ? 'ReLoop classifier' : 'NVIDIA Nemotron',
        );
      }
    },
  );
  test(
    'use vetted actions rather than model-generated handling instructions',
    () async {
      final scan = await scanPhoto(
        photo,
        'test',
        environment: {},
        circuitBreaker: VisionCircuitBreaker(),
        clientFactory: () => MockClient(
          (req) async => http.Response(
            completion().body.replaceAll(
              'Separate by resin code',
              'Burn the item',
            ),
            200,
          ),
        ),
      );
      expect(
        scan['suggestedRecoveryMethods'],
        contains('Check the resin code'),
      );
      expect(scan['description'], startsWith('Suggestion only.'));
    },
  );
  test(
    'reject weak or split votes and low contrast even when one label leads',
    () {
      expect(reliableVotes([45, 20, 20, 15], 100, 30), isFalse);
      expect(reliableVotes([52, 48], 100, 30), isFalse);
      expect(reliableVotes([90, 10], 100, 2), isFalse);
      expect(reliableVotes([65, 35], 100, 30), isTrue);
    },
  );
  test(
    'an explicit Unknown is not overridden or forwarded to another host',
    () async {
      var hits = 0;
      final scan = await scanPhoto(
        {...photo, 'allowVisionFallback': true},
        'test',
        environment: {
          'VISION_FALLBACK_URL': 'https://example.org/completions',
          'VISION_FALLBACK_MODEL': 'other',
          'VISION_FALLBACK_KEY': 'secondary',
        },
        clientFactory: () => MockClient((req) async {
          hits++;
          return http.Response(
            completion().body.replaceAll('Plastic', 'Unknown'),
            200,
          );
        }),
      );
      expect(hits, 1);
      expect(scan['source'], 'NVIDIA Nemotron');
      expect(scan['materialCategory'], 'Unknown');
      expect(scan['probableSubtype'], isEmpty);
      expect(scan['description'], contains('uncertain'));
    },
  );
  test(
    'oversized provider response falls back even when JSON is valid',
    () async {
      final r = await scanPhoto(
        photo,
        'test',
        environment: {},
        circuitBreaker: VisionCircuitBreaker(),
        clientFactory: () => MockClient(
          (req) async =>
              http.Response('${' ' * 65536}${completion().body}', 200),
        ),
      );
      expect(r['source'], 'ReLoop classifier');
    },
  );
  test('provider may not set source or invent a category', () {
    final parsed = parseScan(
      '```json\n${jsonEncode({...result, 'source': 'spoof'})}\n```',
    );
    expect(parsed, result);
    for (final invalid in [
      [],
      {...result, 'materialCategory': 'Made up'},
      {...result, 'description': 'X' * 241},
      {
        ...result,
        'suggestedRecoveryMethods': ['a', 'b', 'c', 'd'],
      },
    ]) {
      expect(() => parseScan(jsonEncode(invalid)), throwsFormatException);
    }
  });
  test('JPEG metadata is stripped before sharing', () {
    final input = img.Image(width: 80, height: 90);
    input.exif.imageIfd.make = 'PrivateDevice';
    final original = img.encodeJpg(input);
    final decoded = decodePhoto(original, mime: 'image/jpeg');
    expect(decoded.exif.imageIfd.make, 'PrivateDevice');
    final stripped = img.decodeJpg(base64Decode(visionJpeg(decoded)))!;
    expect(stripped.exif.imageIfd.make, isNull);
  });
  test('malformed payloads are rejected before any network attempt', () async {
    for (final bad in [
      {'mime': 'image/jpeg'},
      {'image': '%%%'},
      {'image': 'A' * 440004},
      {'image': base64Encode(img.encodePng(img.Image(width: 31, height: 70)))},
      {
        'image': base64Encode(
          img.encodePng(img.Image(width: 1500, height: 1500)),
        ),
      },
      {
        'image': base64Encode([255, 216, 255, ...List.filled(50, 0)]),
        'mime': 'image/jpeg',
      },
    ]) {
      await expectLater(
        scanPhoto(
          {...photo, ...bad},
          'test',
          environment: {},
          circuitBreaker: VisionCircuitBreaker(),
          clientFactory: () => throw StateError('unexpected request'),
        ),
        throwsFormatException,
      );
    }
  });
  test('no key works offline', () async {
    final r = await scanPhoto(photo, null, environment: {});
    expect(r['source'], 'ReLoop classifier');
    expect(r['materialCategory'], 'Unknown');
  });
  test(
    'sends a resized JPEG and recovers from an unavailable primary',
    () async {
      final requests = <http.Request>[];
      final r = await scanPhoto(
        photo,
        'test',
        environment: {'NVIDIA_VERIFIED_VISION_MODEL': 'alternate'},
        circuitBreaker: VisionCircuitBreaker(),
        clientFactory: () => MockClient((req) async {
          requests.add(req);
          return requests.length == 1 ? http.Response('', 503) : completion();
        }),
      );
      expect(requests.length, 2);
      expect(r['source'], 'NVIDIA alternate');
      final url =
          jsonDecode(
                requests.first.body,
              )['messages'][0]['content'][1]['image_url']['url']
              as String;
      expect(url, startsWith('data:image/jpeg;base64,'));
      final jpg = base64Decode(url.split(',').last);
      expect(jpg.length, lessThanOrEqualTo(174000));
      expect(img.decodeJpg(jpg)!.width, 720);
    },
  );
  test('timeout and malformed response use local fallback', () async {
    var count = 0;
    final r = await scanPhoto(
      photo,
      'test',
      environment: {'NVIDIA_VERIFIED_VISION_MODEL': 'alternate'},
      circuitBreaker: VisionCircuitBreaker(),
      attemptLimit: const Duration(milliseconds: 30),
      clientFactory: () => MockClient((req) async {
        if (++count == 1)
          await Future<void>.delayed(const Duration(milliseconds: 100));
        return http.Response('not JSON', 200);
      }),
    );
    expect(count, 2);
    expect(r['source'], 'ReLoop classifier');
  });
  test(
    'secondary endpoint requires explicit opt-in and uses its own key',
    () async {
      const env = {
        'VISION_FALLBACK_URL': 'https://example.org/v1/chat/completions',
        'VISION_FALLBACK_MODEL': 'test-model',
        'VISION_FALLBACK_KEY': 'secondary',
      };
      final requests = <http.Request>[];
      http.Client client() => MockClient((req) async {
        requests.add(req);
        return completion();
      });
      await scanPhoto(photo, null, environment: env, clientFactory: client);
      expect(requests, isEmpty);
      final r = await scanPhoto(
        {...photo, 'allowVisionFallback': true},
        null,
        environment: env,
        clientFactory: client,
      );
      expect(r['materialCategory'], 'Plastic');
      expect(requests.single.url.host, 'example.org');
      expect(requests.single.headers['Authorization'], 'Bearer secondary');
    },
  );
  test('unsupported formats do not reach classifier', () {
    expect(
      () => classify(img.encodeBmp(img.Image(width: 64, height: 64))),
      throwsFormatException,
    );
  });
  test('rejects blank recovery actions', () {
    expect(
      () => parseScan(
        jsonEncode({
          ...result,
          'suggestedRecoveryMethods': [' '],
        }),
      ),
      throwsFormatException,
    );
  });
}
