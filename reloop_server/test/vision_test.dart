import 'dart:convert';
import 'package:test/test.dart';
import 'package:reloop_server/src/market.dart';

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
}
