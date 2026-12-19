import 'dart:convert';

import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';

void main() {
  const buyer = 1, carrier = 2, seller = 3, other = 4;
  const ref = {'orderId': 10};
  late J state, order;
  final now = DateTime.utc(2026, 12, 19, 12);
  J call(int uid, String action, [J args = const {}]) =>
      apply(state, action, {'token': 'user$uid', ...ref, ...args});

  setUp(() {
    state = initial();
    for (final uid in [buyer, carrier, seller, other]) {
      state['users'].add({
        'id': uid,
        'role': ['Industry', 'Transporter', 'Household', 'Household'][uid - 1],
        'name': 'User $uid',
        'location': 'Hyd',
        'session': hash('user$uid'),
        'expires': 4102444800000,
      });
    }
    state['next'] = 11;
    state['supplies'].add(<String, dynamic>{
      'scope': 0,
      'id': 5,
      'owner': seller,
      'kg': 2,
    });
    state['demands'].add(<String, dynamic>{
      'scope': 0,
      'id': 6,
      'owner': buyer,
      'kg': 3,
    });
    state['trips'].add(<String, dynamic>{
      'scope': 0,
      'id': 7,
      'owner': carrier,
      'capacity': 4,
    });
    order = {
      'id': 10,
      'scope': 0,
      'owner': buyer,
      'buyerId': buyer,
      'carrier': carrier,
      'demandId': 6,
      'tripId': 7,
      'kg': 10,
      'material': 'PET',
      'cost': 30,
      'solo': 180,
      'parts': <J>[
        {'id': 5, 'owner': seller, 'kg': 10, 'price': 20},
      ],
      'status': 'Accepted',
      'secureHandoff': true,
    };
    state['orders'].add(order);
  });

  bool act(int uid, String action, [J args = const {}, DateTime? at]) =>
      operate(state, action, {...ref, ...args}, 0, uid, false, at ?? now);
  String issue(int uid, String stage) {
    expect(act(uid, 'issueCode', {'stage': stage}), isTrue);
    return orderView(order, uid, now)['handoffCode'];
  }

  test('multi-lot code belongs to buyer; codes expire and rotate', () {
    order['parts'].first['kg'] = 7;
    order['parts'].add({'id': 8, 'owner': other, 'kg': 3});
    for (final uid in [other, seller, carrier]) {
      expect(
        () => act(uid, 'issueCode', {'stage': 'pickup'}),
        throwsFormatException,
      );
    }
    expect(
      () => act(buyer, 'issueCode', {'stage': 'deliver'}),
      throwsFormatException,
    );
    final first = issue(buyer, 'pickup');
    final next = issue(buyer, 'pickup');
    expect(next, isNot(first));
    expect(
      () => act(carrier, 'pickup', {'code': first}),
      throwsFormatException,
    );
    final later = now.add(const Duration(minutes: 10));
    expect(orderView(order, buyer, later), isNot(contains('handoffCode')));
    expect(
      () => act(carrier, 'pickup', {'code': next}, later),
      throwsFormatException,
    );
    expect(order['status'], 'Accepted');
  });

  test('handoff throttles guesses and issuer can replace a locked code', () {
    final first = issue(seller, 'pickup');
    for (var i = 0; i < 5; ++i) {
      expect(
        () => act(carrier, 'pickup', {'code': '000000'}),
        throwsFormatException,
      );
    }
    expect(
      () => act(carrier, 'pickup', {'code': first}),
      throwsFormatException,
    );
    act(carrier, 'pickup', {'code': issue(seller, 'pickup')});
    expect(order['status'], 'Collected');
  });

  test('old and practice orders retain code-free custody and role checks', () {
    expect(act(buyer, 'recover'), isFalse);
    expect(
      () => operate(state, 'pickup', ref, 99, carrier, true, now),
      throwsFormatException,
    );
    expect(
      () => operate(state, 'pickup', ref, 0, buyer, true, now),
      throwsFormatException,
    );
    expect(operate(state, 'pickup', ref, 0, carrier, true, now), isTrue);
    order.remove('secureHandoff');
    expect(act(buyer, 'deliver'), isTrue);
    expect(order['status'], 'Delivered');
  });

  void checkStock(int stock, int demand, int capacity) {
    expect(state['supplies'].first['kg'], stock);
    expect(state['demands'].first['kg'], demand);
    expect(state['trips'].first['capacity'], capacity);
  }

  test(
    'only buyer can cancel before collection, returning reservations once',
    () {
      state['supplies'].insert(0, {'id': 5, 'scope': 66, 'kg': 20});
      expect(() => act(seller, 'cancel'), throwsFormatException);
      expect(act(buyer, 'cancel'), isTrue);
      expect(order['status'], 'Cancelled');
      expect(() => act(buyer, 'cancel'), throwsFormatException);
      expect(state['supplies'].removeAt(0)['kg'], 20);
      checkStock(12, 13, 14);
    },
  );

  test('direct order cancellation cannot reopen withdrawn supplier stock', () {
    order.remove('demandId');
    order['tripId'] = -1;
    state['supplies'].first.addAll(<String, dynamic>{'closed': true, 'kg': 0});
    act(buyer, 'cancel');
    checkStock(0, 3, 4);
    expect(order['unreleased'].single['kg'], 10);
  });

  test(
    'failure holds reservations, invalidates codes and allows buyer retry',
    () {
      final code = issue(seller, 'pickup');
      expect(() => act(buyer, 'failPickup'), throwsFormatException);
      expect(
        () => act(buyer, 'reschedule', {'schedule': '2026-12-20T01:00Z'}),
        throwsFormatException,
      );
      act(carrier, 'failPickup', {'reason': 'No access'});
      expect(order['status'], 'Failed');
      expect(order['failureReason'], 'No access');
      checkStock(2, 3, 4);
      expect(
        () => act(carrier, 'pickup', {'code': code}),
        throwsFormatException,
      );
      for (final invalid in [
        'tomorrow',
        '2026-12-18T10:00Z',
        '2026-12-32T11:00Z',
      ]) {
        expect(
          () => act(buyer, 'reschedule', {'schedule': invalid}),
          throwsFormatException,
        );
      }
      const slot = {'schedule': '2026-12-20T01:00:00Z'};
      expect(() => act(carrier, 'reschedule', slot), throwsFormatException);
      act(buyer, 'reschedule', slot);
      expect(order['status'], 'Accepted');
      expect(
        order['schedule'],
        DateTime.utc(2026, 12, 20, 1).toIso8601String(),
      );
      expect(order, isNot(contains('expiresAt')));
      expect(
        () => act(carrier, 'pickup', {'code': code}),
        throwsFormatException,
      );
      act(carrier, 'pickup', {'code': issue(seller, 'pickup')});
      expect(() => act(buyer, 'cancel'), throwsFormatException);
      checkStock(2, 3, 4);
    },
  );

  test('pickup codes never outlive a reservation; delivery is independent', () {
    final deadline = now.add(const Duration(minutes: 1));
    order['expiresAt'] = deadline.toIso8601String();
    final code = issue(seller, 'pickup');
    expect(orderView(order, seller, now)['codeExpiresAt'], order['expiresAt']);
    expect(orderView(order, seller, deadline), isNot(contains('handoffCode')));
    act(carrier, 'pickup', {'code': code});
    final delivery = issue(carrier, 'deliver');
    expireOrders(state, 0, deadline);
    act(buyer, 'deliver', {'code': delivery}, deadline);
    expect(order['status'], 'Delivered');
  });

  test('expiry sweep removes stale secrets without expiring legacy stock', () {
    final code = issue(seller, 'pickup');
    expireOrders(state, 0, now.add(const Duration(minutes: 11)));
    expect(jsonEncode(order), isNot(contains('"$code"')));
    expect(order['status'], 'Accepted');
  });

  test('retry respects the demand deadline and updates explicit expiry', () {
    order['expiresAt'] = '2026-12-19T20:00:00Z';
    order['deadline'] = '2026-12-21T00:00:00Z';
    act(carrier, 'failPickup');
    expect(
      () => act(buyer, 'reschedule', {'schedule': '2026-12-22T00:00:00Z'}),
      throwsFormatException,
    );
    act(buyer, 'reschedule', {'schedule': '2026-12-20T05:30:00+05:30'});
    expect(order['schedule'], '2026-12-20T00:00:00.000Z');
    expireOrders(state, 0, DateTime.utc(2026, 12, 20));
    expect(order['status'], 'Accepted');
    expireOrders(state, 0, DateTime.utc(2026, 12, 21));
    expect(order['status'], 'Expired');
    checkStock(12, 13, 14);
  });

  test(
    'a failed pooled pickup releases the exact booked quantities on cancellation',
    () {
      order['parts'].first['kg'] = 8;
      order['parts'].add({'id': 8, 'owner': other, 'kg': 2});
      state['supplies'].add({'id': 8, 'scope': 0, 'owner': other, 'kg': 1});
      call(carrier, 'failPickup');
      final result = call(buyer, 'cancel');
      expect(result['orders'].single['status'], 'Cancelled');
      expect(result['supplies'].last['kg'], 3);
      checkStock(10, 13, 14);
    },
  );

  test('expiry is explicit, scoped, pre-custody only and idempotent', () {
    final stamp = now.toIso8601String();
    final untouched = <J>[
      {...order, 'id': 11},
      {...order, 'id': 12, 'scope': 66, 'expiresAt': stamp},
      {...order, 'id': 13, 'status': 'Collected', 'expiresAt': stamp},
      {...order, 'id': 14, 'expiresAt': '2026-12-20T12:00:00Z'},
    ];
    state['orders'].addAll(untouched);
    final before = jsonEncode(untouched);
    order['expiresAt'] = stamp;
    act(carrier, 'failPickup', {}, now.subtract(const Duration(minutes: 1)));
    expireOrders(state, 0, now);
    expireOrders(state, 0, now);
    expect(jsonEncode(untouched), before);
    expect(order['status'], 'Expired');
    expect(() => act(buyer, 'cancel'), throwsFormatException);
    checkStock(12, 13, 14);
  });

  test('participants can dispute an active handoff but not a closed order', () {
    issue(seller, 'pickup');
    expect(() => act(other, 'dispute'), throwsFormatException);
    expect(() => act(buyer, 'reject'), throwsFormatException);
    expect(act(seller, 'dispute', {'reason': 'Damaged'}), isTrue);
    expect(order['status'], 'Disputed');
    expect(order['disputedBy'], seller);
    expect(order['disputeReason'], 'Damaged');
    expect(orderView(order, seller, now), isNot(contains('handoffCode')));
    expect(() => act(buyer, 'cancel'), throwsFormatException);
    expect(() => act(carrier, 'pickup'), throwsFormatException);
    expect(() => act(carrier, 'dispute'), throwsFormatException);
    checkStock(2, 3, 4);
  });

  test('rejection records all collected kg without restocking or recovery', () {
    order['status'] = 'Collected';
    issue(carrier, 'deliver');
    expect(() => act(carrier, 'reject'), throwsFormatException);
    expect(act(buyer, 'reject'), isTrue);
    expect(order['status'], 'Rejected');
    expect(order['rejectedKg'], 10);
    expect(() => act(buyer, 'deliver'), throwsFormatException);
    expect(
      () => call(buyer, 'recover', {'method': 'Recycle'}),
      throwsFormatException,
    );
    checkStock(2, 3, 4);
  });

  test(
    'partial delivery preserves the manifest and apportions whole kg exactly',
    () {
      order['status'] = 'Collected';
      order['parts'] = <J>[
        {'id': 5, 'owner': seller, 'kg': 6, 'price': 20},
        {'id': 8, 'owner': other, 'kg': 3, 'price': 10},
        {'id': 9, 'owner': other, 'kg': 1, 'price': 40},
      ];
      final code = issue(carrier, 'deliver');
      final before = jsonEncode(order);
      for (final kg in [0, -1, 11, 2.5, '2', null]) {
        expect(
          () => act(buyer, 'deliver', {'code': code, 'receivedKg': kg}),
          throwsFormatException,
        );
        expect(jsonEncode(order), before);
      }
      act(buyer, 'deliver', {'code': code, 'receivedKg': 4});
      expect(order['originalKg'], 10);
      expect(order['kg'], 4);
      expect(order['rejectedKg'], 6);
      expect(order['originalParts'].map((x) => x['kg']), [6, 3, 1]);
      expect(order['parts'].map((x) => x['kg']), [3, 1, 0]);
      expect(() => act(buyer, 'dispute'), throwsFormatException);
      expect(() => act(buyer, 'reject'), throwsFormatException);
      final result = call(buyer, 'recover', {'method': 'Recycle'});
      expect(result['impact']['recoveredKg'], 4);
      expect(result['impact']['value'], 70);
      expect(call(seller, 'snapshot')['proceeds'], 60);
      expect(call(other, 'snapshot')['proceeds'], 10);
      checkStock(2, 3, 4);
    },
  );

  test('every feasible partial weight conserves kg and bounds each share', () {
    for (var received = 1; received < 10; received++) {
      order.addAll({
        'status': 'Collected',
        'kg': 10,
        'secureHandoff': false,
        'parts': <J>[
          for (final kg in [1, 2, 3, 4]) {'kg': kg, 'owner': seller},
        ],
      });
      act(buyer, 'deliver', {'receivedKg': received});
      var total = 0;
      for (final (i, J part) in (order['parts'] as List).indexed) {
        final ideal = received * (i + 1) / 10;
        expect(part['kg'], inInclusiveRange(ideal.floor(), ideal.ceil()));
        total += part['kg'] as int;
      }
      expect(total, received);
      expect(total + (order['rejectedKg'] as int), 10);
    }
  });

  test('live custody requires a code shown only to the appropriate issuer', () {
    expect(() => call(carrier, 'pickup'), throwsFormatException);
    expect(
      () => call(buyer, 'issueCode', {'stage': 'pickup'}),
      throwsFormatException,
    );
    final pickup = call(seller, 'issueCode', {
      'stage': 'pickup',
    })['orders'].single['handoffCode'];
    expect(pickup, matches(RegExp(r'^\d{6}$')));
    for (final uid in [buyer, carrier, other]) {
      expect(jsonEncode(call(uid, 'snapshot')), isNot(contains('"$pickup"')));
    }
    expect(
      () => call(carrier, 'pickup', {'code': 'wrong'}),
      throwsFormatException,
    );
    expect(
      () => call(buyer, 'pickup', {'code': pickup}),
      throwsFormatException,
    );
    call(carrier, 'pickup', {'code': pickup});
    expect(order['collectedAt'], isNotNull);
    expect(jsonEncode(order), isNot(contains('"$pickup"')));
    expect(
      () => call(carrier, 'pickup', {'code': pickup}),
      throwsFormatException,
    );
    expect(
      () => call(buyer, 'deliver', {'code': pickup}),
      throwsFormatException,
    );
    final delivery = call(carrier, 'issueCode', {
      'stage': 'deliver',
    })['orders'].single['handoffCode'];
    expect(jsonEncode(call(buyer, 'snapshot')), isNot(contains('"$delivery"')));
    call(buyer, 'deliver', {'code': delivery});
    expect(order['status'], 'Delivered');
    expect(order['deliveredAt'], isNotNull);
    expect(jsonEncode(order), isNot(contains('"$delivery"')));
    expect(
      () => call(buyer, 'deliver', {'code': delivery}),
      throwsFormatException,
    );
  });
}
