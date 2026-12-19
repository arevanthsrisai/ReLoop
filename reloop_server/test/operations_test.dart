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
  J issue(int uid, String stage, {int quantity = 10}) {
    final args = {
      'leg': stage == 'pickup' ? 'pickup:$uid' : 'delivery',
      'quantity': quantity,
    };
    final ticket = transfer(order, 'issueTransfer', args, uid, now, false);
    return {...args, ...ticket, 'code': ticket['qr']};
  }

  J confirm(J args, [DateTime? at]) =>
      transfer(order, 'confirmTransfer', args, carrier, at ?? now, false);
  test(
    'separate supplier receipts, rotation, expiry and one consolidated delivery',
    () {
      order['parts'].first['kg'] = 7;
      order['parts'].add({'id': 8, 'owner': other, 'kg': 3});
      expect(() => issue(buyer, 'pickup'), throwsFormatException);
      expect(() => issue(carrier, 'deliver'), throwsFormatException);
      final first = issue(seller, 'pickup', quantity: 7);
      final next = issue(seller, 'pickup', quantity: 7);
      final second = issue(other, 'pickup', quantity: 3);
      expect(next['qr'], isNot(first['qr']));
      expect(confirm(first), contains('error'));
      expect(
        () => confirm(next, now.add(const Duration(minutes: 10))),
        throwsFormatException,
      );
      confirm(next);
      expect(order['status'], 'Accepted');
      expect(() => confirm(next), throwsFormatException);
      expect(() => act(buyer, 'cancel'), throwsFormatException);
      expect(() => act(carrier, 'failPickup'), throwsFormatException);
      confirm(second);
      expect(order['status'], 'Collected');
      final split = issue(buyer, 'deliver', quantity: 4);
      confirm(split);
      expect(order['status'], 'Collected');
      expect(() => act(buyer, 'reject'), throwsFormatException);
      expect(
        () => call(buyer, 'recover', {'method': 'Recycle'}),
        throwsFormatException,
      );
      confirm(issue(buyer, 'deliver', quantity: 6));
      expect(order['status'], 'Delivered');
      expect(order['transfers'], hasLength(4));
      expect(state['supplies'].first['kg'], 2);
      expect(state['demands'].first['kg'], 3);
      expect(state['trips'].first['capacity'], 4);
    },
  );
  test('persistent attempt budget and issuer rotation', () {
    final first = issue(seller, 'pickup');
    for (var i = 0; i < 5; i++) {
      expect(confirm({...first, 'code': 'wrong'}), contains('error'));
    }
    expect(() => confirm(first), throwsFormatException);
    confirm(issue(seller, 'pickup'));
    expect(order['status'], 'Collected');
  });
  test('no legacy code bypass; practice remains isolated', () {
    expect(act(buyer, 'recover'), isFalse);
    expect(
      () => operate(state, 'pickup', ref, 99, carrier, true, now),
      throwsFormatException,
    );
    expect(
      () => operate(state, 'pickup', ref, 0, buyer, true, now),
      throwsFormatException,
    );
    order.remove('secureHandoff');
    expect(() => act(carrier, 'pickup'), throwsFormatException);
    expect(operate(state, 'pickup', ref, 0, carrier, true, now), isTrue);
    expect(operate(state, 'deliver', ref, 0, buyer, true, now), isTrue);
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
      expect(() => confirm(code), throwsFormatException);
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
      expect(() => confirm(code), throwsFormatException);
      confirm(issue(seller, 'pickup'));
      expect(() => act(buyer, 'cancel'), throwsFormatException);
      checkStock(2, 3, 4);
    },
  );

  test('pickup codes never outlive a reservation; delivery is independent', () {
    final deadline = now.add(const Duration(minutes: 1));
    order['expiresAt'] = deadline.toIso8601String();
    final code = issue(seller, 'pickup');
    expect(code['expiresAt'], order['expiresAt']);
    expect(orderView(order, seller, deadline), isNot(contains('handoffCode')));
    confirm(code);
    final delivery = issue(buyer, 'deliver');
    expireOrders(state, 0, deadline);
    confirm(delivery, deadline);
    expect(order['status'], 'Delivered');
  });

  test('expiry sweep removes stale secrets without expiring legacy stock', () {
    final code = issue(seller, 'pickup');
    expireOrders(state, 0, now.add(const Duration(minutes: 11)));
    expect(
      () => confirm(code, now.add(const Duration(minutes: 11))),
      throwsFormatException,
    );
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
    issue(buyer, 'deliver');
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
      final code = issue(buyer, 'deliver', quantity: 4);
      final before = jsonEncode(order);
      for (final kg in [0, -1, 11, 2.5, '2', null]) {
        expect(() => confirm({...code, 'quantity': kg}), throwsFormatException);
        expect(jsonEncode(order), before);
      }
      operate(state, 'deliver', {...ref, 'receivedKg': 4}, 0, buyer, true, now);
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
      operate(
        state,
        'deliver',
        {...ref, 'receivedKg': received},
        0,
        buyer,
        true,
        now,
      );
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

  test(
    'authenticated exchange: proof stays private, binds quantity, cannot replay',
    () {
      const args = {...ref, 'leg': 'pickup:3', 'quantity': 10};
      expect(() => call(buyer, 'issueTransfer', args), throwsFormatException);
      final ticket = call(seller, 'issueTransfer', args);
      expect(ticket['manual'], hasLength(8));
      for (final uid in [buyer, seller, carrier, other]) {
        final output = jsonEncode(call(uid, 'snapshot'));
        expect(output, isNot(contains(ticket['qr'])));
        expect(output, isNot(contains(ticket['manual'])));
        expect(output, isNot(contains('_challenges')));
      }
      final input = {
        ...args,
        'code': ticket['manual'],
        'reference': ticket['reference'],
      };
      expect(() => call(other, 'reviewTransfer', input), throwsFormatException);
      expect(
        () => call(buyer, 'confirmTransfer', input),
        throwsFormatException,
      );
      expect(
        () => call(carrier, 'confirmTransfer', {...input, 'quantity': 9}),
        throwsFormatException,
      );
      expect(call(carrier, 'reviewTransfer', input)['quantity'], 10);
      final receipt = call(
        carrier,
        'confirmTransfer',
        input,
      )['confirmedTransfer'];
      expect(receipt['sender'], seller);
      expect(receipt['recipient'], carrier);
      expect(receipt['at'], isNotNull);
      expect(
        () =>
            call(carrier, 'confirmTransfer', {...input, 'code': ticket['qr']}),
        throwsFormatException,
      );
      expect(
        () =>
            call(carrier, 'issueTransfer', {'leg': 'delivery', 'quantity': 10}),
        throwsFormatException,
      );
      final delivery = call(buyer, 'issueTransfer', {
        'leg': 'delivery',
        'quantity': 10,
      });
      expect(delivery['qr'], isNot(ticket['qr']));
      final result = call(carrier, 'confirmTransfer', {
        'leg': 'delivery',
        'quantity': 10,
        'reference': delivery['reference'],
        'code': delivery['qr'],
      });
      expect(result['orders'].single['status'], 'Delivered');
      expect(result['impact']['recoveredKg'], 0);
      expect(
        call(buyer, 'recover', {'method': 'Recycle'})['impact']['recoveredKg'],
        10,
      );
    },
  );
}
