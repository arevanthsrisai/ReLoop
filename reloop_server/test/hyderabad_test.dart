import 'dart:convert';

import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';

void main() {
  late J s;
  const types = ['supplies', 'demands', 'offers', 'orders', 'trips'];
  Iterable<J> rows(String type, int scope) => (s[type] as List).cast<J>().where(
    (x) => x['scope'] == scope && x['region'] == 'HYD',
  );
  setUp(() {
    s = initial()
      ..['next'] = 200
      ..['judging26'] = {'host': 112};
    for (final (key, role) in [
      ('host', 'Household'),
      ('household', 'Household'),
      ('industry', 'Industry'),
      ('transport', 'Transporter'),
      ('recycler', 'Recycler'),
      ('collector', 'Collector'),
    ]) {
      s['users'].add({
        'id': 112 + s['users'].length,
        'role': role,
        'email': '$key@test.com',
        'judgingOnly': key != 'host',
        'session': hash(key),
        'expires': 4102444800000,
      });
    }
    s['supplies'].add({'id': 190, 'scope': -26, 'material': 'PET', 'kg': 10});
  });
  test('seeding is additive and persists per scope through JSON reload', () {
    final users = jsonEncode(s['users']), old = jsonEncode(s['supplies'].first);
    for (final scope in [-26, -1112]) {
      seedHyderabad(s, 112, scope);
      for (final type in types) {
        expect(rows(type, scope), isNotEmpty);
        for (final x in rows(type, scope)) {
          expect(x['demo'], true);
          if (scope != -26) expect(x['owner'], 112);
        }
      }
    }
    expect(jsonEncode(s['users']), users);
    expect(jsonEncode(s['supplies'].first), old);
    rows('supplies', -26).first['kg'] = 0;
    final before = jsonEncode(s);
    s = jsonDecode(before);
    for (final scope in [-26, -1112, 0, -1113]) {
      seedHyderabad(s, 112, scope);
    }
    expect(jsonEncode(s), before);
    final ids = [
      for (final type in types)
        for (final x in s[type])
          if (x['region'] == 'HYD') x['id'],
    ];
    expect(
      ids.toSet(),
      unorderedEquals([for (int i = 200; i < s['next']; i++) i]),
    );
    expect(ids.toSet().length, ids.length);
  });
  test('ordinary accounts cannot stand in for a judging actor', () {
    s['users'].last['judgingOnly'] = false;
    final before = jsonEncode(s);
    seedHyderabad(s, 112, -26);
    expect(jsonEncode(s), before);
  });
  for (final scope in [-26, -1112]) {
    test('balanced inventory, routes, offers and recovery in $scope', () {
      seedHyderabad(s, 112, scope);
      J byId(String type, int id) =>
          rows(type, scope).singleWhere((x) => x['id'] == id);
      final consumed = <int>{};
      for (final order in rows('orders', scope)) {
        final d = byId('demands', order['demandId']),
            t = byId('trips', order['tripId']);
        expect(order['owner'], d['owner']);
        expect(order['buyerId'], d['owner']);
        expect(order['carrier'], t['owner']);
        expect(t['location'], d['location']);
        expect(t['originalCapacity'] - t['capacity'], order['kg']);
        expect(d['originalKg'] - d['kg'], order['kg']);
        var kg = 0;
        for (final part in order['parts']) {
          final lot = byId('supplies', part['id']);
          expect(consumed.add(part['id']), isTrue);
          expect(lot['material'], d['material']);
          expect(lot['originalKg'] - lot['kg'], part['kg']);
          for (final field in ['price', 'quality', 'condition', 'owner']) {
            expect(part[field], isNotNull);
            expect(part[field], lot[field]);
          }
          kg += part['kg'] as int;
        }
        expect(kg, order['kg']);
        final times = [
          for (final key in [
            'acceptedAt',
            if (order['status'] != 'Accepted') 'collectedAt',
            if (order['status'] == 'Delivered') 'deliveredAt',
            if (order['method'] != null) 'recoveredAt',
          ])
            DateTime.parse(order[key]),
        ];
        expect(times, orderedEquals(times.toList()..sort()));
        expect(DateTime.parse(order['updated']), times.last);
        if (order['method'] != null) {
          expect(order['status'], 'Delivered');
          expect(order['method'], d['recovery']);
        }
      }
      expect(
        rows(
          'orders',
          scope,
        ).where((o) => o['recoveredAt'] != null).map((o) => o['method']),
        containsAll(['Reuse', 'Recycle', 'Remanufacture', 'Repair']),
      );
      for (final offer in rows('offers', scope)) {
        final lot = byId('supplies', offer['supplyId']);
        expect(offer['seller'], lot['owner']);
        expect(offer['kg'], lessThanOrEqualTo(lot['kg']));
        if (scope == -26) expect(offer['seller'], isNot(offer['owner']));
      }
      for (final d in rows('demands', scope).where((x) => x['kg'] > 0)) {
        const grades = ['Any', 'Mixed', 'Sorted', 'Ready'];
        final lots = rows('supplies', scope).where(
          (x) =>
              x['material'] == d['material'] &&
              x['price'] <= d['price'] &&
              grades.indexOf(x['quality']) >= grades.indexOf(d['minQuality']) &&
              (scope != -26 || x['owner'] != d['owner']),
        );
        expect(
          lots.fold<int>(0, (sum, x) => sum + (x['kg'] as int)),
          greaterThanOrEqualTo(d['kg']),
        );
        expect(
          rows('trips', scope).where(
            (t) => t['location'] == d['location'] && t['capacity'] >= d['kg'],
          ),
          isNotEmpty,
        );
      }
    });
  }
}
