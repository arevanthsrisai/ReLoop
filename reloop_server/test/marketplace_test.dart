import 'dart:convert';

import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';

void main() {
  late J s;
  const seller = 'Household', buyer = 'Commercial', carrier = 'Collector';
  const lot = {
    'material': 'PET',
    'location': 'Hyderabad',
    'kg': 10,
    'price': 20,
  };
  final gift = {...lot, 'price': 0, 'intent': 'Donate'};
  final collect = {...lot, 'price': 0, 'intent': 'Collect'};
  J act(String who, String action, [J data = const {}]) =>
      apply(s, action, {'token': who, ...data});
  setUp(() {
    s = initial();
    for (final role in [
      seller,
      buyer,
      carrier,
      'Transporter',
      'Municipal',
      'Aggregator',
      'Industry',
    ]) {
      s['users'].add({
        'id': s['next']++,
        'name': role,
        'role': role,
        'location': 'Hyderabad',
        'session': hash(role),
        'expires': 4102444800000,
      });
    }
  });

  test('public sellerRole comes from the account on each listing type', () {
    final input = {...lot, 'sellerRole': 'Municipal'};
    act(buyer, 'supply', input);
    act(seller, 'demand', input);
    act(carrier, 'trip', {...input, 'capacity': 10, 'km': 4, 'cost': 20});
    final public = act('Industry', 'snapshot');
    expect(public['supplies'].single['sellerRole'], buyer);
    expect(public['demands'].single['sellerRole'], seller);
    expect(public['trips'].single['sellerRole'], carrier);
  });

  test('intent defaults for new and old sales without rewriting old rows', () {
    expect(act(seller, 'supply', lot)['supplies'].single['intent'], 'Sell');
    s['supplies'].single.remove('intent');
    final view = act(seller, 'snapshot');
    expect(view['supplies'].single['intent'], 'Sell');
    expect(view['history'].single['intent'], 'Sell');
    expect(s['supplies'].single, isNot(contains('intent')));
    for (final input in [
      {...lot, 'intent': 'Other'},
      {...lot, 'price': 0},
      {...gift, 'price': 1},
      {...gift, 'deliveryCost': 100},
      {...collect, 'price': -1},
      {...collect, 'price': 0.5},
    ]) {
      expect(() => act(seller, 'supply', input), throwsFormatException);
    }
    expect(
      act(seller, 'supply', {
        ...collect,
        'price': 15,
      })['history'].last['intent'],
      'Collect',
    );
  });

  test('free-only demand matches zero-fee batches and ranks free pickup', () {
    final hub = act('Aggregator', 'createHub', {
      ...lot,
      'name': 'Court',
      'target': 20,
      'capacity': 20,
      'scheduledAt': DateTime.now()
          .toUtc()
          .add(const Duration(days: 1))
          .toIso8601String(),
    })['hubs'].single;
    for (final free in [gift, collect]) {
      final id = act(seller, 'supply', free)['supplies'].last['id'];
      act(seller, 'joinHub', {'id': id, 'hubId': hub['id']});
    }
    act(seller, 'supply', lot);
    final demand = act(buyer, 'demand', {...lot, 'kg': 20, 'price': 0});
    expect(demand['hubs'].single['viable'], true);
    final ref = {
      'demandId': demand['demands'].single['id'],
      'tripId': -1,
      'pickupCost': 0,
    };
    final match = act(buyer, 'match', ref);
    expect(match['bookableKg'], 20);
    expect(match['parts'], hasLength(2));
    expect(match['options'].single['landedCost'], 0);
    expect(match['options'].single['score'], inInclusiveRange(0, 100));
    final order = act(buyer, 'accept', {
      ...ref,
      'parts': match['parts'],
    })['orders'].single;
    expect(order['value'], 0);
    expect(order['cost'], 0);
  });

  test(
    'donors cannot pay themselves via freight and Collect requires pickup',
    () {
      act(carrier, 'supply', gift);
      act(carrier, 'trip', {...lot, 'cost': 90, 'km': 4, 'capacity': 10});
      final demand = act(buyer, 'demand', lot)['demands'].single;
      final ref = {'demandId': demand['id']};
      final match = act(buyer, 'match', ref);
      expect(match['options'].single['id'], -1);
      expect(
        () => act(seller, 'supply', {...collect, 'deliveryCost': 5}),
        throwsFormatException,
      );
    },
  );

  test('paid freight for free material is distinct from seller proceeds', () {
    act(seller, 'supply', gift);
    final trip = act(carrier, 'trip', {
      ...lot,
      'cost': 90,
      'km': 4,
      'capacity': 10,
    })['trips'].single;
    final demand = act(buyer, 'demand', {...lot, 'price': 0})['demands'].single;
    final ref = {'demandId': demand['id']};
    final match = act(buyer, 'match', ref);
    expect(match['options'].first['score'], inInclusiveRange(0, 100));
    final order = act(buyer, 'accept', {
      ...ref,
      'parts': match['parts'],
      'tripId': trip['id'],
    })['orders'].single;
    expect(order['value'], 0);
    expect(order['cost'], 90);
    expect(
      act(buyer, 'cancel', {
        'orderId': order['id'],
      })['trips'].single['capacity'],
      10,
    );
  });

  test(
    'claimPickup reserves once and uses secure direct custody through recovery',
    () {
      final id = act(seller, 'supply', collect)['supplies'].single['id'];
      act(buyer, 'bid', {'supplyId': id, 'kg': 5, 'price': 0, 'cost': 0});
      final claim = {'id': id};
      final result = act(carrier, 'claimPickup', {
        ...claim,
        'buyerId': 999,
        'cost': 22,
        'kg': 1,
      });
      final o = result['orders'].single;
      expect(result['supplies'], isEmpty);
      expect(o['kg'], 10);
      expect(o['value'], 0);
      expect(o['cost'], 0);
      expect(o['tripId'], -1);
      expect(o['demandId'], isNull);
      expect(o['owner'], result['user']['id']);
      expect(o['buyerId'], o['owner']);
      expect(o['carrier'], o['owner']);
      expect(o['parts'].single['id'], id);
      expect(o['secureHandoff'], true);
      expect(o['expiresAt'], isNotNull);
      expect(
        () => act('Transporter', 'claimPickup', claim),
        throwsFormatException,
      );
      expect(act(buyer, 'snapshot')['orders'], isEmpty);
      expect(
        act(buyer, 'snapshot')['offers'].single['status'],
        'Allocation changed',
      );
      final ref = {'orderId': o['id']};
      final pickup = {...ref, 'stage': 'pickup'};
      expect(() => act(carrier, 'issueCode', pickup), throwsFormatException);
      final code = act(
        seller,
        'issueCode',
        pickup,
      )['orders'].single['handoffCode'];
      expect(act(carrier, 'snapshot')['orders'].single['handoffCode'], isNull);
      expect(() => act(carrier, 'pickup', ref), throwsFormatException);
      expect(
        () => act(buyer, 'pickup', {...ref, 'code': code}),
        throwsFormatException,
      );
      act(carrier, 'pickup', {...ref, 'code': code});
      expect(() => act(carrier, 'cancel', ref), throwsFormatException);
      expect(() => act(carrier, 'deliver', ref), throwsFormatException);
      final delivery = act(carrier, 'issueCode', {
        ...ref,
        'stage': 'deliver',
      })['orders'].single;
      act(carrier, 'deliver', {
        ...ref,
        'code': delivery['handoffCode'],
        'receivedKg': 9,
      });
      final recovery = {...ref, 'method': 'Recycle'};
      expect(() => act(seller, 'recover', recovery), throwsFormatException);
      final recovered = act(carrier, 'recover', recovery);
      expect(recovered['impact']['recoveredKg'], 9);
      expect(recovered['impact']['freight'], 0);
      expect(recovered['earnings'], 0);
      expect(() => act(carrier, 'recover', recovery), throwsFormatException);
      final history = act(seller, 'snapshot');
      expect(history['history'].single['intent'], 'Collect');
      expect(history['history'].single['kg'], 0);
      expect(history['orders'].single['method'], 'Recycle');
      expect(history['proceeds'], 0);
    },
  );

  test(
    'only carriers can claim another open free unbatched Collect lot in scope',
    () {
      for (final data in [
        lot,
        gift,
        {...collect, 'price': 1},
      ]) {
        final row = act(seller, 'supply', data)['supplies'].last;
        expect(
          () => act(carrier, 'claimPickup', {'id': row['id']}),
          throwsFormatException,
        );
      }
      final id = act(carrier, 'supply', collect)['supplies'].last['id'];
      final claim = {'id': id, 'role': 'Collector'};
      for (final who in [seller, buyer, 'Industry', carrier]) {
        expect(() => act(who, 'claimPickup', claim), throwsFormatException);
      }
      for (final key in ['demo', 'cityDemo']) {
        expect(
          () => act('Transporter', 'claimPickup', {...claim, key: true}),
          throwsFormatException,
        );
      }
      final hub = act('Municipal', 'createHub', {
        ...lot,
        'name': 'Depot',
        'target': 10,
        'capacity': 10,
        'scheduledAt': DateTime.now()
            .toUtc()
            .add(const Duration(days: 1))
            .toIso8601String(),
      })['hubs'].single;
      act(carrier, 'joinHub', {...claim, 'hubId': hub['id']});
      expect(
        () => act('Aggregator', 'claimPickup', claim),
        throwsFormatException,
      );
      act(carrier, 'leaveHub', claim);
      for (final who in ['Transporter', 'Municipal', 'Aggregator']) {
        final order = act(who, 'claimPickup', claim)['orders'].last;
        final ref = {'orderId': order['id']};
        act(who, 'failPickup', ref);
        expect(() => act(carrier, 'cancel', ref), throwsFormatException);
        expect(act(who, 'cancel', ref)['supplies'].last['kg'], 10);
        expect(() => act(who, 'cancel', ref), throwsFormatException);
      }
      act(carrier, 'close', {...claim, 'kind': 'supplies'});
      expect(
        () => act('Transporter', 'claimPickup', claim),
        throwsFormatException,
      );
    },
  );

  test('only private city practice can simulate a self-claim', () {
    const city = {'cityDemo': true};
    final id = act(seller, 'supply', {
      ...collect,
      ...city,
    })['supplies'].single['id'];
    final o = act(seller, 'claimPickup', {...city, 'id': id})['orders'].single;
    final ref = {...city, 'orderId': o['id']};
    act(seller, 'pickup', ref);
    expect(act(seller, 'deliver', ref)['orders'].single['status'], 'Delivered');
    expect(act(seller, 'snapshot')['orders'], isEmpty);
    final pet = act(seller, 'supply', {
      ...collect,
      'demo': true,
    })['supplies'].single;
    expect(
      () => act(seller, 'claimPickup', {'id': pet['id'], 'demo': true}),
      throwsFormatException,
    );
  });

  test('a donation stays free through edits, offers and direct booking', () {
    final row = act(seller, 'supply', gift)['supplies'].single;
    final id = row['id'];
    s = jsonDecode(jsonEncode(s));
    expect(act(buyer, 'snapshot')['supplies'].single['intent'], 'Donate');
    final change = {'id': id, 'kg': 8, 'price': 0};
    expect(
      () => act(seller, 'edit', {...change, 'price': 1, 'intent': 'Sell'}),
      throwsFormatException,
    );
    act(seller, 'edit', change);
    final bid = {'supplyId': id, 'kg': 8, 'price': 0, 'cost': 0};
    expect(
      () => act(buyer, 'bid', {...bid, 'price': 1, 'cost': 10}),
      throwsFormatException,
    );
    final offer = act(buyer, 'bid', bid)['offers'].single;
    final ref = {'offerId': offer['id']};
    expect(
      () => act(seller, 'counter', {...ref, 'price': 10}),
      throwsFormatException,
    );
    final order = act(seller, 'agree', ref)['orders'].single;
    expect(order['value'], 0);
    expect(order['cost'], 0);
    expect(order['parts'].single['price'], 0);
  });
}
