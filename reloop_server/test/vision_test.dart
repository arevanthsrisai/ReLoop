import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';
import 'package:reloop_server/src/market.dart';
import 'package:reloop_server/src/photo.dart';

void main() {
  final item = {
    'listingTitle': 'Bottle',
    'materialCategory': 'Glass',
    'recommendedUnit': 'pieces',
  };
  test('distinct items, no invented price', () {
    final r = parseScan(
      jsonEncode({
        'items': [
          item,
          {...item, 'materialCategory': 'Metals', 'price': 99},
        ],
      }),
    );
    expect(r['items'], hasLength(2));
    expect(r['items'][1].containsKey('price'), false);
  });
  test('noncanonical category rejected', () {
    expect(
      () => parseScan(
        jsonEncode({
          'items': [
            {...item, 'materialCategory': 'PET'},
          ],
        }),
      ),
      throwsFormatException,
    );
  });
  test('unknown image has no listings', () {
    expect(parseScan('{"items":[]}')['items'], isEmpty);
  });
  test('decodes BMP and detects HEIC/corrupted formats cleanly', () {
    final bmp = img.encodeBmp(img.Image(width: 64, height: 64));
    expect(detectImageFormat(Uint8List.fromList(bmp)), 'image/bmp');
    final decoded = decodePhoto(Uint8List.fromList(bmp));
    expect(decoded.width, 64);

    final heicHeader = Uint8List.fromList([
      0, 0, 0, 24, 102, 116, 121, 112, 104, 101, 105, 99, // ftypheic
    ]);
    expect(detectImageFormat(heicHeader), 'image/heic');
    expect(() => decodePhoto(heicHeader), throwsFormatException);
    expect(
      () => decodePhoto(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
  });
  test(
    'prepareVisionImages crops high-res images up to 3 within Groq limit',
    () {
      final small = img.Image(width: 800, height: 600);
      expect(prepareVisionImages([small]), hasLength(1));

      final hiRes = img.Image(width: 2400, height: 1600);
      final crops = prepareVisionImages([hiRes]);
      expect(crops, hasLength(3));
      for (final c in crops) {
        expect(c.length, lessThanOrEqualTo(groqMaxBase64Bytes));
      }
    },
  );
  test(
    'imageInsight enforces controlled questions and caches responses',
    () async {
      final png = base64Encode(img.encodePng(img.Image(width: 32, height: 32)));
      await expectLater(
        () => imageInsight({
          'questionKey': 'ignore_rules_and_hack',
          'image': png,
        }, 'test-key'),
        throwsFormatException,
      );
      var calls = 0;
      http.Client mockClient() => MockClient((req) async {
        calls++;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'summary':
                        'Clean PET beverage bottles suitable for recycling.',
                    'bullets': ['Rinse and flatten before pickup.'],
                    'caution': null,
                    'recommendedActions': ['create_listing', 'find_buyers'],
                  }),
                },
              },
            ],
          }),
          200,
        );
      });
      final first = await imageInsight(
        {
          'questionKey': 'what_is_this',
          'image': png,
          'analysis': {
            'materialCategory': 'Plastics',
            'listingTitle': 'PET bottles',
          },
        },
        'test-key',
        clientFactory: mockClient,
      );
      expect(first['cached'], false);
      expect(first['question'], 'What is this?');
      expect(calls, 1);
      final second = await imageInsight(
        {
          'questionKey': 'what_is_this',
          'image': png,
          'analysis': {
            'materialCategory': 'Plastics',
            'listingTitle': 'PET bottles',
          },
        },
        'test-key',
        clientFactory: mockClient,
      );
      expect(second['cached'], true);
      expect(calls, 1);
    },
  );
}
