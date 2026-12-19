import 'dart:convert';
import 'dart:typed_data';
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
    expect(() => decodePhoto(Uint8List.fromList([1, 2, 3])), throwsFormatException);
  });
  test('prepareVisionImages crops high-res images up to 3 within Groq limit', () {
    final small = img.Image(width: 800, height: 600);
    expect(prepareVisionImages([small]), hasLength(1));

    final hiRes = img.Image(width: 2400, height: 1600);
    final crops = prepareVisionImages([hiRes]);
    expect(crops, hasLength(3));
    for (final c in crops) {
      expect(c.length, lessThanOrEqualTo(groqMaxBase64Bytes));
    }
  });
}
