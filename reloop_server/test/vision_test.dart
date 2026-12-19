import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:reloop_server/src/fallback.dart';
import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';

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
  test(
    'oversized provider response falls back even when JSON is valid',
    () async {
      final r = await scanPhoto(
        photo,
        'test',
        environment: {},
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
