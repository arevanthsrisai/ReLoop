import 'transfer_helper.dart';
import 'package:test/test.dart';
import 'package:reloop_server/src/market.dart';

void main() {
  late J state;
  J act(String who, String action, [J args = const {}]) =>
      apply(state, action, {'token': who, ...args});
  const lot = {
    'material': 'PET',
    'location': 'Guntur',
    'kg': 20,
    'price': 24,
    'deliveryMethod': 'Buyer pickup',
  };
  // Exercise old bookings against a pre-freight demand without changing the RPC.
  void legacyDemand() => state['demands'].single.remove('deliveryMethod');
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
      legacyDemand();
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
      legacyDemand();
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
    expect(act(c, 'demand', lot)['demands'].single['buyerRole'], c);
    expect(() => act(h, 'trip', lot), throwsFormatException);
  });
  test('partial lot, seller delivery, role checks, impact exactly once', () {
    act(h, 'supply', {...lot, 'deliveryCost': 80});
    final d = {
      'demandId': act(b, 'demand', {...lot, 'kg': 12})['demands'].single['id'],
    };
    legacyDemand();
    final m = act(b, 'match', d);
    expect(m['options'].length, 2);
    final booking = {...d, 'parts': m['parts'], 'tripId': -2};
    expect(() => act(r, 'accept', booking), throwsFormatException);
    final out = act(b, 'accept', booking);
    expect(out['supplies'].single['kg'], 8);
    expect(() => act(b, 'accept', booking), throwsFormatException);
    final ref = {'orderId': out['orders'].single['id']};
    expect(() => act(c, 'pickup', ref), throwsFormatException);
    handover(act, b, h, ref['orderId']);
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
    legacyDemand();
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
  test(
    'priceGuide, buyer matching, bidirectional proposals and personal impact work end-to-end',
    () {
      final s = initial();
      J runAs(String token, String action, [J p = const {}]) =>
          apply(s, action, {'token': token, ...p});
      runAs('', 'register', {
        'email': 'ind@example.invalid',
        'password': 'password1',
        'role': 'Household',
        'location': 'Kukatpally, Hyderabad',
        'name': 'Ananya',
      });
      final ind = runAs('', 'login', {
        'email': 'ind@example.invalid',
        'password': 'password1',
      })['token'];
      runAs('', 'register', {
        'email': 'buyer@example.invalid',
        'password': 'password1',
        'role': 'Industry',
        'location': 'Balanagar, Hyderabad',
        'name': 'Deccan Works',
      });
      final buyer = runAs('', 'login', {
        'email': 'buyer@example.invalid',
        'password': 'password1',
      })['token'];

      // Insufficient data initially
      final emptyGuide = runAs(ind, 'priceGuide', {'material': 'Plastics'});
      expect(emptyGuide['sufficient'], false);

      // Buyer posts demand; another supply exists -> priceGuide becomes sufficient
      final d = runAs(buyer, 'demand', {
        'deliveryMethod': 'Buyer pickup',
        'material': 'Plastics',
        'kg': 30,
        'price': 28,
        'location': 'Balanagar, Hyderabad',
      })['demands'].single;
      runAs(buyer, 'supply', {
        'material': 'Plastics',
        'kg': 15,
        'price': 22,
        'location': 'Jeedimetla, Hyderabad',
      });
      final guide = runAs(ind, 'priceGuide', {'material': 'Plastics'});
      expect(guide['sufficient'], true);
      expect(guide['minPrice'], 22);
      expect(guide['maxPrice'], 28);
      expect(guide['isDemoData'], false);

      // Individual posts 20 kg Plastics -> immediately receives buyerMatches (partial match)
      final created = runAs(ind, 'supply', {
        'material': 'Plastics',
        'kg': 20,
        'price': 24,
        'location': 'Kukatpally, Hyderabad',
      });
      final matches = created['buyerMatches'] as List;
      expect(matches.length, 1);
      expect(matches.single['buyerName'], 'Deccan Works');
      expect(matches.single['bookableKg'], 20);
      expect(matches.single['matchType'], 'Full');
      expect(matches.single['transportKnown'], true);
      expect(matches.single['netEarnings'], 560);
      expect(matches.single['distanceKm'], greaterThan(0));

      // Individual sends selling proposal -> Buyer counters -> Individual accepts
      final offer = runAs(ind, 'proposeSale', {
        'demandId': d['id'],
        'supplyId': created['createdSupply']['id'],
        'kg': 20,
        'price': 26,
        'deliveryMethod': 'Buyer pickup',
        'cost': 0,
      })['offers'].single;
      expect(offer['direction'], 'sell');
      expect(offer['awaitingParty'], d['owner']);

      final countered = runAs(buyer, 'counter', {
        'offerId': offer['id'],
        'price': 25,
      })['offers'].single;
      expect(countered['status'], 'Countered');
      expect(countered['awaitingParty'], created['user']['id']);

      // Pending order does not count in personal impact yet
      final agreed = runAs(ind, 'agree', {'offerId': offer['id']});
      final ord = agreed['orders'].single;
      expect(ord['status'], 'Accepted');
      expect(agreed['personal']['completedTransactions'], 0);
      expect(agreed['personal']['salesEarnings'], 0);

      // Complete pickup, delivery, and recovery using secure handoff codes
      handover(runAs, ind, buyer, ord['id']);
      final beforeRecover = runAs(ind, 'snapshot');
      expect(beforeRecover['personal']['completedSales'], 1);
      expect(beforeRecover['personal']['salesEarnings'], 500);
      expect(beforeRecover['personal']['soldKg'], 20);
      expect(beforeRecover['personal']['recoveredKg'], 0);

      runAs(buyer, 'recover', {'orderId': ord['id'], 'method': 'Recycle'});
      final afterRecover = runAs(ind, 'snapshot');
      expect(afterRecover['personal']['recoveredKg'], 20);
    },
  );
  test(
    'collectorOpportunities aggregates fragmented supply, supports both models and tracks recurring partners',
    () {
      final s = initial();
      J runAs(String token, String action, [J p = const {}]) =>
          apply(s, action, {'token': token, ...p});

      runAs('', 'register', {
        'email': 'col@example.invalid',
        'password': 'password1',
        'role': 'Collector',
        'location': 'Balanagar, Hyderabad',
        'name': 'Twin City Collector',
      });
      final col = runAs('', 'login', {
        'email': 'col@example.invalid',
        'password': 'password1',
      })['token'];
      runAs('', 'register', {
        'email': 'ind2@example.invalid',
        'password': 'password1',
        'role': 'Industry',
        'location': 'Balanagar, Hyderabad',
        'name': 'Deccan Paper Mills',
      });
      final ind = runAs('', 'login', {
        'email': 'ind2@example.invalid',
        'password': 'password1',
      })['token'];
      runAs('', 'register', {
        'email': 'hh@example.invalid',
        'password': 'password1',
        'role': 'Household',
        'location': 'Kukatpally, Hyderabad',
        'name': 'Local Homes',
      });
      final hh = runAs('', 'login', {
        'email': 'hh@example.invalid',
        'password': 'password1',
      })['token'];

      // Collector adds a trip rate card (200 kg capacity, ₹300 fee)
      final trip = runAs(col, 'trip', {
        'capacity': 200,
        'cost': 300,
        'km': 10,
        'location': 'Balanagar, Hyderabad',
        'fuelPrice': 95,
        'efficiency': 12,
        'overhead': 20,
      })['trips'].single;

      // Industry needs 100 kg Paper & Cardboard at ₹18/kg
      final dem = runAs(ind, 'demand', {
        'deliveryMethod': 'ReLoop',
        'volume': 600,
        'material': 'Paper & Cardboard',
        'kg': 100,
        'price': 18,
        'location': 'Balanagar, Hyderabad',
      })['demands'].single;

      // Four household listings: 20, 35, 15, 30 kg at ₹10/kg
      final supplyIds = <int>[];
      for (final kg in [20, 35, 15, 30]) {
        final created = runAs(hh, 'supply', {
          'material': 'Paper & Cardboard',
          'kg': kg,
          'price': 10,
          'location': 'Kukatpally, Hyderabad',
        });
        supplyIds.add(created['createdSupply']['id'] as int);
      }

      final oppRes = runAs(col, 'collectorOpportunities');
      final opps = oppRes['opportunities'] as List;
      expect(opps.length, 1);
      final opp = opps.single;
      expect(opp['combinedKg'], 100);
      expect(opp['fulfillmentPct'], 100);
      expect(opp['supplierCount'], 4);
      expect(opp['totalSupplierPayments'], 1000);
      expect(opp['expectedIndustryPayment'], 1800);
      expect(opp['expensesKnown'], true);
      expect(opp['estimatedExpenses'], greaterThan(0));
      expect(opp['aggregationNetEarnings'], lessThan(800));
      expect(opp['isRecurringPartner'], false);

      // Collector accepts partial cluster (first 2 suppliers = 55 kg) via Aggregation model
      final accepted = runAs(col, 'acceptOpportunity', {
        'demandId': dem['id'],
        'model': 'aggregation',
        'tripId': trip['id'],
        'estimatedExpenses': opp['estimatedExpenses'],
        'parts': [
          {'supplyId': supplyIds[0], 'kg': 20},
          {'supplyId': supplyIds[1], 'kg': 35},
        ],
      });
      expect(accepted['orders'], isEmpty);
      final a = accepted['collectorAgreements'].single['id'];
      expect(
        runAs(hh, 'collectorDecision', {
          'id': a,
          'decision': 'approve',
        })['orders'],
        isEmpty,
      );
      final ord1 = runAs(ind, 'collectorDecision', {
        'id': a,
        'decision': 'approve',
      })['orders'].single;
      expect(ord1['kg'], 55);
      expect(ord1['collectorModel'], 'aggregation');

      handover(runAs, hh, col, ord1['id']);
      handover(runAs, ind, col, ord1['id']);

      // Second opportunity for remaining 45 kg shows recurring partner!
      final oppRes2 = runAs(col, 'collectorOpportunities');
      final opp2 = (oppRes2['opportunities'] as List).single;
      expect(opp2['requiredKg'], 45);
      expect(opp2['isRecurringPartner'], true);
      expect(opp2['priorDeliveries'], 1);

      // Accept remaining 45 kg using Transportation model (₹300 fee)
      final accepted2 = runAs(col, 'acceptOpportunity', {
        'demandId': dem['id'],
        'model': 'transportation',
        'collectionFee': 300,
        'tripId': trip['id'],
        'estimatedExpenses': 50,
        'parts': [
          {'supplyId': supplyIds[2], 'kg': 15},
          {'supplyId': supplyIds[3], 'kg': 30},
        ],
      });
      final b = accepted2['collectorAgreements'].last['id'];
      runAs(ind, 'collectorDecision', {'id': b, 'decision': 'approve'});
      final ord2 = runAs(hh, 'collectorDecision', {
        'id': b,
        'decision': 'approve',
      })['orders'].last;
      handover(runAs, hh, col, ord2['id']);
      final done = handover(runAs, ind, col, ord2['id']);

      final colSnap = runAs(col, 'snapshot');
      expect(colSnap['collector']['completedCollections'], 2);
      expect(colSnap['collector']['transportedKg'], 100);
      expect(colSnap['collector']['recurringPartners'], 1);
      expect(colSnap['collector']['earnings'], greaterThan(0));
      expect(done['orders'].length, 2);
    },
  );

  test(
    'extended profile persists phone, bio, avatar, collector fields and preferences',
    () {
      final updated = act(c, 'profile', {
        'name': 'Raju Logistics',
        'location': 'Madhapur',
        'phone': '+91 9876543210',
        'bio': 'Daily cardboard and plastic pickup',
        'avatar': 'db:12',
        'vehicle': 'Tata Ace',
        'vehicleCapacity': 750,
        'serviceAreas': 'Madhapur, Kondapur',
        'prefs': {
          'notifyOffers': true,
          'notifyOrders': false,
          'approxPublicLocation': true,
        },
      });
      final u = updated['user'] as Map;
      expect(u['name'], 'Raju Logistics');
      expect(u['phone'], '+91 9876543210');
      expect(u['bio'], 'Daily cardboard and plastic pickup');
      expect(u['avatar'], 'db:12');
      expect(u['vehicle'], 'Tata Ace');
      expect(u['vehicleCapacity'], 750);
      expect(u['serviceAreas'], 'Madhapur, Kondapur');
      expect((u['prefs'] as Map)['notifyOrders'], isFalse);

      final cleared = act(c, 'profile', {
        'name': 'Raju Logistics',
        'location': 'Madhapur',
        'removeAvatar': true,
      });
      expect((cleared['user'] as Map).containsKey('avatar'), isFalse);
    },
  );

  test(
    'rich material provenance, reserved stock, completed counts and match reasons',
    () {
      final future = DateTime.now()
          .toUtc()
          .add(const Duration(days: 5))
          .toIso8601String();
      final sup = act(h, 'supply', {
        'material': 'Plastics',
        'kg': 30,
        'price': 22,
        'location': 'Kukatpally, Hyderabad',
        'quality': 'Sorted',
        'listingTitle': 'Clean HDPE drums',
        'probableSubtype': 'HDPE',
        'visibleCondition': 'Rinsed and dry',
        'packaging': 'Stacked on pallet',
        'storageConditions': 'Covered shed',
        'handlingRequirements': 'Wear gloves',
        'materialSource': 'Household utility',
        'negotiable': true,
        'availableUntil': future,
        'aiFields': ['probableSubtype'],
        'confirmedFields': ['quality', 'packaging', 'visibleCondition'],
      });
      final created = sup['createdSupply'] as Map;
      expect(created['createdAt'], isNotNull);
      expect(created['packaging'], 'Stacked on pallet');
      expect(created['aiFields'], ['probableSubtype']);
      expect(created['confirmedFields'], contains('packaging'));

      final dem = act(b, 'demand', {
        'material': 'Plastics',
        'kg': 20,
        'price': 28,
        'location': 'Balanagar, Hyderabad',
        'minQuality': 'Sorted',
        'deliveryMethod': 'Buyer pickup',
      });
      final demandId = (dem['demands'] as List).last['id'];
      final buyers = act(h, 'matchBuyers', {'supplyId': created['id']});
      final firstBuyer = (buyers['buyers'] as List).first as Map;
      expect(firstBuyer['reasons'], isA<List>());
      expect((firstBuyer['reasons'] as List), isNotEmpty);

      final m = act(b, 'match', {'demandId': demandId});
      final firstOpt = (m['options'] as List).first as Map;
      expect(firstOpt['reasons'], isA<List>());
      expect((firstOpt['reasons'] as List), isNotEmpty);

      final req = act(b, 'requestTransport', {
        'demandId': demandId,
        'parts': m['parts'],
        'deliveryMethod': 'Buyer pickup',
      });
      final job = (req['freight'] as List).last as Map;
      act(b, 'freightApprove', {
        'jobId': job['id'],
        'revision': job['revision'],
      });
      final booked = act(h, 'freightApprove', {
        'jobId': job['id'],
        'revision': job['revision'],
      });
      expect((booked['reservedBySupply'] as Map)['${created['id']}'], 20);
      final orderId = (booked['orders'] as List).last['id'];
      handover(act, h, b, orderId);
      final after = act(h, 'snapshot');
      expect((after['ownerCompletedOrders'] as Map)['1'], 1);
    },
  );
}
