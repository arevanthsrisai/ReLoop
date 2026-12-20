import 'package:test/test.dart';
import 'package:reloop_server/src/market.dart';

void main() {
  late J s;
  const h = 'Household', b = 'Manufacturer', a = 'Aggregator', c = 'Collector';
  J call(String role, String action, [J data = const {}]) =>
      apply(s, action, {'token': role, ...data});
  const lot = {
    'deliveryMethod': 'Buyer pickup',
    'material': 'HDPE',
    'location': 'Hyderabad',
    'price': 30,
    'kg': 10,
  };
  String after(int hours) =>
      DateTime.now().toUtc().add(Duration(hours: hours)).toIso8601String();
  setUp(() {
    s = initial();
    for (final role in [h, b, a, c]) {
      s['users'].add({
        'role': role,
        'session': hash(role),
        'expires': 4102444800000,
        'name': role,
        'id': s['next']++,
        'location': 'Hyderabad',
      });
    }
  });
  test(
    'hub capacity, ownership, compatible supply, handling costs, single inventory',
    () {
      final req = {
        ...lot,
        'name': 'Ward A',
        'target': 15,
        'capacity': 20,
        'handlingCost': 30,
        'scheduledAt': after(12),
      };
      expect(() => call(h, 'createHub', req), throwsFormatException);
      final hub = call(a, 'createHub', req)['hubs'].single;
      J join(String who, int id) =>
          call(who, 'joinHub', {'hubId': hub['id'], 'id': id});
      final first = call(h, 'supply', lot)['supplies'].last['id'];
      expect(() => join(a, first), throwsFormatException);
      join(h, first);
      final d = call(b, 'demand', {
        ...lot,
        'kg': 20,
        'deadline': after(20),
      })['demands'].single;
      final ref = {'demandId': d['id']};
      expect(call(b, 'match', ref)['left'], 20);
      final wrong = call(h, 'supply', {
        ...lot,
        'material': 'Steel',
      })['supplies'].last['id'];
      expect(() => join(h, wrong), throwsFormatException);
      final second = call(h, 'supply', lot)['supplies'].last['id'];
      final ready = join(h, second)['hubs'].single;
      expect(ready['kg'], 20);
      expect(ready['viable'], true);
      final extra = call(h, 'supply', {
        ...lot,
        'price': 50,
      })['supplies'].last['id'];
      expect(() => join(h, extra), throwsFormatException);
      final match = call(b, 'match', ref);
      expect(match['parts'].first['handlingShare'], 15);
      expect(match['solo'], 180);
      final unread = call(a, 'snapshot')['unread'];
      expect(unread, greaterThan(0));
      expect(call(a, 'markRead')['unread'], 0);
      s['demands'].single.remove('deliveryMethod'); // Legacy booking.
      final booking = call(b, 'accept', {
        ...ref,
        'parts': match['parts'],
        'tripId': -1,
        'pickupCost': 50,
      });
      expect(booking['hubs'].single['reserved'], 20);
      expect(() => join(h, extra), throwsFormatException);
      final key = {'orderId': booking['orders'].single['id']};
      expect(call(a, 'snapshot')['orders'].length, 1);
      expect(call(b, 'cancel', key)['hubs'].single['kg'], 20);
      expect(() => call(b, 'cancel', key), throwsFormatException);
    },
  );
  test(
    'do not merge conflicting deadlines; rounded handling sums to the batch fee',
    () {
      final due = after(4);
      final base = call(b, 'demand', {
        ...lot,
        'deadline': due,
      })['demands'].single;
      call(b, 'demand', {...lot, 'deadline': after(7)});
      expect(
        () => call(b, 'combine', {'demandId': base['id']}),
        throwsFormatException,
      );
      final batch = call(a, 'createHub', {
        ...lot,
        'name': 'Court',
        'handlingCost': 10,
        'capacity': 10,
        'target': 3,
        'scheduledAt': after(1),
      })['hubs'].single;
      for (var i = 0; i < 3; i++) {
        final id = call(h, 'supply', {...lot, 'kg': 1})['supplies'].last['id'];
        call(h, 'joinHub', {'id': id, 'hubId': batch['id']});
      }
      final parts = call(b, 'match', {'demandId': base['id']})['parts'] as List;
      expect(parts.fold<int>(0, (n, x) => n + (x['handlingShare'] as int)), 10);
    },
  );
  test('transport economics and late routes', () {
    call(h, 'supply', lot);
    final d = call(b, 'demand', {
      ...lot,
      'deadline': after(12),
    })['demands'].single;
    for (final delay in [6, 24]) {
      call(c, 'trip', {
        'capacity': 20,
        'cost': 200,
        'km': 12,
        'location': 'Hyderabad',
        'efficiency': 12,
        'overhead': 30,
        'fuelPrice': 95,
        'availableAt': after(delay),
      });
    }
    final m = call(b, 'match', {'demandId': d['id']});
    expect(m['options'].length, 2);
    final route = m['options'].first;
    expect(route['fuelLitres'], 1);
    expect(route['dieselKg'], 2.64);
    expect(route['net'], 75);
    expect(route['utilization'], 50);
  });
}
