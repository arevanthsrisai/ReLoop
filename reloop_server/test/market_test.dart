import 'package:test/test.dart';
import 'package:reloop_server/src/market.dart';

void main() {
  late J state;
  J act(String who, String action, [J args = const {}]) =>
      apply(state, action, {'token': who, ...args});
  const lot = {'material': 'PET', 'location': 'Guntur', 'kg': 20, 'price': 24};
  setUp(() {
    state = initial();
    for (final role in [
      'Household',
      'Industry',
      'Recycler',
      'Collector',
      'Commercial',
    ]) {
      state['users'].add({
        'id': state['next']++,
        'role': role,
        'name': role,
        'location': 'Guntur',
        'session': hash(role),
        'expires': 4102444800000,
      });
    }
  });
  const h = 'Household', b = 'Industry', c = 'Collector', r = 'Recycler';
  for (final buyer in [h, 'Commercial']) {
    test('$buyer can bid and book its own request, not its own supply', () {
      final own = act(buyer, 'supply', lot)['supplies'].single;
      final id = act(b, 'supply', lot)['supplies'].last['id'];
      final bid = {...lot, 'supplyId': id, 'cost': 10};
      expect(
        () => act(buyer, 'bid', {...bid, 'supplyId': own['id']}),
        throwsFormatException,
      );
      expect(act(buyer, 'bid', bid)['offers'].single['status'], 'Pending');
      final ref = {
        'demandId': act(buyer, 'demand', lot)['demands'].single['id'],
      };
      final parts = act(buyer, 'match', ref)['parts'];
      expect(parts.single['id'], id);
      final booking = {...ref, 'parts': parts, 'tripId': -1, 'pickupCost': 20};
      expect(() => act(r, 'accept', booking), throwsFormatException);
      final result = act(buyer, 'accept', booking);
      expect(result['orders'].single['buyerId'], own['owner']);
      expect(result['offers'].single['status'], 'Allocation changed');
      expect(
        () => act(buyer, 'trip', {...lot, 'capacity': 10, 'cost': 10, 'km': 1}),
        throwsFormatException,
      );
    });
  }
  test(
    'operator isolated rehearsal keeps custody and never joins real stock',
    () {
      for (final user in state['users'].take(2)) {
        user['practiceGroup'] = -305;
      }
      act(h, 'supply', lot);
      expect(act(c, 'snapshot', {'practiceGroup': -305})['supplies'], isEmpty);
      final d = act(b, 'demand', lot)['demands'].single;
      final ref = {'demandId': d['id']};
      final match = act(b, 'match', ref);
      final o = act(b, 'accept', {
        ...ref,
        'parts': match['parts'],
        'tripId': -1,
        'pickupCost': 20,
      })['orders'].single;
      expect(o['scope'], -305);
      expect(o['secureHandoff'], true);
      expect(
        () => act(b, 'pickup', {'orderId': o['id']}),
        throwsFormatException,
      );
    },
  );
  test('negotiation only commits once and reserves agreed weight', () {
    final id = act(h, 'supply', lot)['supplies'].single['id'];
    final bid = {'supplyId': id, 'kg': 12, 'price': 21, 'cost': 50};
    final oid = act(b, 'bid', bid)['offers'].single['id'];
    expect(() => act(b, 'bid', bid), throwsFormatException);
    expect(act(r, 'snapshot')['offers'], isEmpty);
    final ref = {'offerId': oid};
    act(h, 'counter', {...ref, 'price': 23});
    expect(() => act(h, 'agree', ref), throwsFormatException);
    final result = act(b, 'agree', ref);
    expect(result['supplies'].single['kg'], 8);
    expect(result['orders'].single['parts'].single['price'], 23);
    expect(() => act(b, 'agree', ref), throwsFormatException);
  });
  test('profile, hub, renewal and withdrawal enforce ownership', () {
    expect(
      act(h, 'profile', {'name': 'Homes', 'location': 'City'})['user']['name'],
      'Homes',
    );
    final x = act(h, 'supply', {
      ...lot,
      'cadence': 'Weekly',
      'hub': 'Main gate',
    })['supplies'].single;
    expect(x['hub'], 'Main gate');
    final ref = {'id': x['id']};
    expect(() => act(b, 'edit', {...lot, ...ref}), throwsFormatException);
    act(h, 'edit', {...ref, 'price': 20, 'kg': 12});
    expect(() => act(h, 'renew', ref), throwsFormatException);
    x['nextDue'] = '2025-01-01T00:00:00Z';
    expect(act(h, 'renew', ref)['supplies'].length, 2);
    expect(() => act(h, 'renew', ref), throwsFormatException);
    expect(act(h, 'close', {...ref, 'kind': 'supplies'})['supplies'].length, 1);
    expect(() => act(c, 'demand', lot), throwsFormatException);
    expect(() => act(h, 'trip', lot), throwsFormatException);
  });
  test('partial lot, seller delivery, role checks, impact exactly once', () {
    act(h, 'supply', {...lot, 'deliveryCost': 80});
    final d = {
      'demandId': act(b, 'demand', {...lot, 'kg': 12})['demands'].single['id'],
    };
    final m = act(b, 'match', d);
    expect(m['options'].length, 2);
    final booking = {...d, 'parts': m['parts'], 'tripId': -2};
    expect(() => act(r, 'accept', booking), throwsFormatException);
    final out = act(b, 'accept', booking);
    expect(out['supplies'].single['kg'], 8);
    expect(() => act(b, 'accept', booking), throwsFormatException);
    final ref = {'orderId': out['orders'].single['id']};
    expect(() => act(c, 'pickup', ref), throwsFormatException);
    act(h, 'pickup', {
      ...ref,
      'code': act(h, 'issueCode', {
        ...ref,
        'stage': 'pickup',
      })['orders'].single['handoffCode'],
    });
    expect(() => act(r, 'deliver', ref), throwsFormatException);
    act(b, 'deliver', {
      ...ref,
      'code': act(h, 'issueCode', {
        ...ref,
        'stage': 'deliver',
      })['orders'].single['handoffCode'],
    });
    expect(() => act(b, 'deliver', ref), throwsFormatException);
    expect(act(r, 'snapshot')['communityKg'], 12);
    expect(act(r, 'snapshot')['orders'], isEmpty);
  });
  test('repeat isolated PET only after confirmed delivery', () {
    J demo(String a, [J p = const {}]) => act(h, a, {'demo': true, ...p});
    var snap = demo('seed');
    for (var round = 1; round <= 2; round++) {
      final d = {'demandId': snap['demands'].single['id']};
      final m = demo('match', d);
      expect(m['parts'].length, 5);
      final o = demo('accept', {
        ...d,
        'parts': m['parts'],
        'tripId': m['options'].first['id'],
      })['orders'].last;
      final ref = {'orderId': o['id']};
      expect(() => demo('replay'), throwsFormatException);
      demo('pickup', ref);
      expect(demo('deliver', ref)['communityKg'], 100 * round);
      snap = demo('replay');
      expect(snap['supplies'].length, 5);
      expect(() => demo('replay'), throwsFormatException);
    }
    expect(act(h, 'snapshot')['communityKg'], 0);
  });
  test('stale preview never consumes stock; matching accepts buyer pickup', () {
    final x = act(h, 'supply', lot)['supplies'].single;
    final d = {
      'demandId': act(b, 'demand', {
        ...lot,
        'price': 32,
      })['demands'].single['id'],
    };
    final preview = act(b, 'match', d);
    act(h, 'edit', {'id': x['id'], 'price': 25, 'kg': 20});
    final request = {
      ...d,
      'parts': preview['parts'],
      'tripId': -1,
      'pickupCost': 120,
    };
    expect(() => act(b, 'accept', request), throwsFormatException);
    expect(act(h, 'snapshot')['supplies'].single['kg'], 20);
    final o = act(b, 'accept', {
      ...request,
      'parts': act(b, 'match', d)['parts'],
    })['orders'].single;
    expect(o['cost'], 120);
    expect(o['carrier'], o['owner']);
    expect(o['score'], inInclusiveRange(0, 100));
  });
  test(
    'invalid payloads and unauthorized access do not disclose private data',
    () async {
      expect(await exchangeMarket('login', '{'), contains('Invalid request'));
      expect(() => act('anonymous', 'snapshot'), throwsFormatException);
      expect(() => act(h, 'supply', {...lot, 'kg': 0}), throwsFormatException);
      expect(
        () => act(h, 'supply', {...lot, 'cadence': 'Hourly'}),
        throwsFormatException,
      );
      expect(act(h, 'snapshot')['user'], isNot(contains('session')));
    },
  );
}
