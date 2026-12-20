import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reloop_flutter/main.dart';
import 'package:reloop_flutter/brand.dart';

import 'exchange_test.dart' show tapLabel;

const part = <String, dynamic>{
  'id': 4,
  'owner': 1,
  'name': 'School',
  'kg': 6,
  'price': 10,
  'location': 'Hyderabad',
  'quality': 'Sorted',
  'condition': 'Clean',
  'reason': 'Same city',
};
const demand = <String, dynamic>{
  'owner': 1,
  'name': 'Factory',
  'id': 9,
  'location': 'Hyderabad',
  'material': 'PET',
  'kg': 10,
  'price': 20,
  'minQuality': 'Sorted',
  'recovery': 'Recycle',
  'localOnly': true,
};
const preview = <String, dynamic>{
  'parts': [part],
  'left': 4,
  'solo': 180,
  'bookableKg': 6,
  'explanation': 'Ranked by recovery fit',
  'options': [
    {
      'id': -1,
      'cost': 180,
      'name': 'Buyer pickup',
      'landedCost': 240,
      'budgetDelta': -120,
    },
  ],
};
final order = <String, dynamic>{
  ...demand,
  'id': 7,
  'kg': 6,
  'carrier': 1,
  'trip': 'Van',
  'parts': [part],
  'solo': 180,
  'cost': 50,
  'status': 'Delivered',
  'acceptedAt': '2026-05-01T12:00:00Z',
  'collectedAt': '2026-05-02T12:00:00Z',
  'deliveredAt': '2026-05-03T12:00:00Z',
  'plannedMethod': 'Recycle',
  'value': 60,
};
const impact = <String, dynamic>{
  'recoveredKg': 6,
  'reusedKg': 0,
  'repairedKg': 0,
  'recycledKg': 6,
  'remanufacturedKg': 0,
  'co2Kg': 7.01,
  'coveredKg': 6,
  'value': 60,
  'participants': 2,
  'rate': 100,
  'freight': 50,
  'baseline': 180,
};
J snapshot(String role) => {
  'user': {
    'role': role,
    'name': 'Participant',
    'id': 1,
    'location': 'Hyderabad',
  },
  'demands': [demand],
  'supplies': [],
  'trips': [],
  'orders': [],
  'notifications': ['Check delivery'],
  'earnings': 50,
  'proceeds': 60,
};
Future<void> launch(
  WidgetTester t,
  double width,
  Future<J> Function(String, J) handler,
) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 820);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: loopTheme(),
      home: Exchange(exchange: handler),
    ),
  );
}

void main() {
  testWidgets(
    'First household visit shows examples without publishing privately',
    (t) async {
      final posts = <J>[];
      await launch(t, 390, (a, p) async {
        if (a == 'login') return {'token': 'test'};
        if (a == 'supply') posts.add(p);
        final demo = p['cityDemo'] == true;
        return {
          ...snapshot('Household'),
          'notifications': [],
          'earnings': 0,
          'proceeds': 0,
          'locked': false,
          'cityDemo': demo,
          'supplies': demo
              ? [
                  {
                    ...part,
                    'material': 'PET',
                    'listingTitle': 'Example bottle',
                  },
                ]
              : [],
          'demands': demo ? [demand] : [],
        };
      });
      await tapLabel(t, 'Sign in');
      expect(find.text('Hyderabad · Demo marketplace'), findsOneWidget);
      for (final (button, intent) in [
        ('Donate', 'Donate'),
        ('Request pickup', 'Collect'),
      ]) {
        await tapLabel(t, button);
        expect(find.text('Asking price (₹/kg)'), findsNothing);
        await t.enterText(find.byType(TextField).first, '4');
        await tapLabel(t, 'Publish');
        expect(posts.last['intent'], intent);
        expect(posts.last['price'], 0);
        expect(posts.last['cityDemo'], isNot(true));
      }
      await tapLabel(t, 'Demand');
      expect(find.text('Request material'), findsOneWidget);
      expect(find.textContaining('Factory'), findsWidgets);
    },
  );
  testWidgets('Retry a lost marketplace response without signing in twice', (
    t,
  ) async {
    int logins = 0, attempts = 0;
    await launch(t, 390, (a, d) async {
      if (a == 'login') {
        logins++;
        return {'token': 'test'};
      }
      expect(d['token'], 'test');
      if (attempts++ == 0) throw TimeoutException('offline');
      return {...snapshot('Household'), 'locked': true};
    });
    await tapLabel(t, 'Sign in');
    await tapLabel(t, 'Retry loading');
    expect(logins, 1);
    expect(find.text('List material'), findsOneWidget);
  });
  testWidgets('Guided collection starts only inside private Hyderabad', (
    t,
  ) async {
    final calls = <(String, J)>[];
    await launch(t, 390, (a, d) async {
      calls.add((a, d));
      if (a == 'login') return {'token': 'test'};
      return {
        ...snapshot('Household'),
        'host': true,
        'judging': d['cityDemo'] != true,
        'cityDemo': d['cityDemo'] == true,
      };
    });
    await tapLabel(t, 'Sign in');
    expect(find.text('Start 20 kg collection'), findsNothing);
    await tapLabel(t, 'Hyderabad demo');
    await t.drag(
      find.byKey(const PageStorageKey('Supply')),
      const Offset(0, 400),
    );
    await t.pumpAndSettle();
    await tapLabel(t, 'Start 20 kg collection');
    expect(calls.last.$1, 'startCollection');
    expect(calls.last.$2['cityDemo'], true);
  });
  for (final width in [320.0, 360.0, 768.0, 1280.0, 1920.0]) {
    testWidgets('Private city partial booking and passport at $width', (
      t,
    ) async {
      final calls = <(String, J)>[];
      await launch(t, width, (a, d) async {
        calls.add((a, d));
        if (a == 'login') return {'token': 'test'};
        if (a == 'match') return preview;
        final city = d['cityDemo'] == true;
        return {
          ...snapshot('Commercial'),
          'host': true,
          'judging': !city,
          'cityDemo': city,
          if (a == 'accept') 'orders': [order],
          if (a == 'recover') ...{
            'orders': [
              {
                ...order,
                'method': 'Recycle',
                'recoveredAt': '2026-05-04T12:00:00Z',
                'co2Kg': 7.01,
              },
            ],
            'impact': impact,
            'communityKg': 6,
          },
        };
      });
      Future<void> tap(String label) => tapLabel(t, label);
      await tap('Sign in');
      await tap('Hyderabad demo');
      expect(calls.last.$1, 'snapshot');
      expect(calls.last.$2, {
        'cityDemo': true,
        'demo': false,
        'live': false,
        'token': 'test',
      });
      expect(find.text('PET demo'), findsNothing);
      expect(find.text('Live'), findsNothing);
      await tap('Notifications (1)');
      expect(find.text('Check delivery'), findsOneWidget);
      await tap('Demand');
      await tap('Match suppliers');
      expect(find.text('Ranked by recovery fit'), findsOneWidget);
      expect(find.textContaining('Same city'), findsOneWidget);
      expect(find.textContaining('4 kg will remain open'), findsOneWidget);
      expect(find.text('₹120 over budget'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '50');
      await t.pumpAndSettle();
      expect(find.text('Landed cost: ₹110'), findsOneWidget);
      expect(find.text('₹10 under budget'), findsOneWidget);
      await tap('Book pickup');
      expect(calls.last.$1, 'accept');
      expect(calls.last.$2['expectedKg'], 10);
      expect(calls.last.$2['parts'], [part]);
      await tap('Orders');
      await tap('View passport');
      expect(find.textContaining('local time'), findsNWidgets(3));
      await tap('Close');
      await tap('Record recovery');
      await tap('Confirm recovery');
      expect(calls.last.$1, 'recover');
      expect(calls.last.$2['method'], 'Recycle');
      expect(calls.last.$2['orderId'], 7);
      expect(find.text('#7 · Delivered'), findsOneWidget);
      expect(find.text('Record recovery'), findsNothing);
      await tap('Impact');
      expect(find.text('6 kg recovered'), findsOneWidget);
      final scroll = find
          .descendant(
            of: find.byKey(const PageStorageKey('Impact')),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(
        find.text('7.01 kg CO₂e avoided'),
        250,
        scrollable: scroll,
      );
      expect(find.textContaining('US EPA WARM v16'), findsWidgets);
      await t.scrollUntilVisible(
        find.text('Material passport #7'),
        350,
        scrollable: scroll,
      );
      await t.pumpAndSettle();
      expect(find.text('Recovered · Recycle'), findsOneWidget);
      expect(calls.skip(2).every((c) => c.$2['cityDemo'] == true), isTrue);
      await tap('Exit demo');
      expect(calls.last.$2['cityDemo'], false);
      expect(find.text('Live'), findsOneWidget);
    });
  }
  testWidgets('Sign-in loading and aggregator demand criteria', (t) async {
    final login = Completer<J>();
    J? post;
    await launch(t, 360, (a, d) async {
      if (a == 'login') return login.future;
      if (a == 'demand') post = d;
      return snapshot('Aggregator');
    });
    Future<void> tap(String label) => tapLabel(t, label);

    await t.tap(find.text('Sign in'));
    await t.pump();
    expect(find.text('Signing in…'), findsOneWidget);
    login.complete({'token': 'test'});
    await t.pumpAndSettle();
    expect(find.textContaining('₹50 estimated gross freight'), findsOneWidget);
    await tap('Trips');
    expect(find.text('Offer transport'), findsOneWidget);
    await tap('Demand');
    await tap('Request material');
    await tap('Any');
    await tap('Ready');
    await tap('Auto');
    await tap('Reuse');
    await tap('Local suppliers only');
    await t.enterText(find.byType(TextField).at(0), '6');
    await t.enterText(find.byType(TextField).at(1), '20');
    await tap('Publish');
    expect(post?['requestId'], matches(RegExp(r'^\d+$')));
    expect(post?['minQuality'], 'Ready');
    expect(post?['recovery'], 'Reuse');
    expect(post?['localOnly'], true);
  });
  testWidgets(
    'Trip retries keep the same request ID; a new submission gets a new ID',
    (t) async {
      final ids = <String>[];
      await launch(t, 768, (a, d) async {
        if (a == 'login') return {'token': 'test'};
        if (a == 'trip') {
          ids.add(d['requestId']);
          if (ids.length == 1) throw Exception('Interrupted');
        }
        return snapshot('Municipal');
      });
      await tapLabel(t, 'Sign in');
      for (var n = 0; n < 2; n++) {
        await tapLabel(t, 'New trip');
        for (final i in [0, 1, 3]) {
          await t.enterText(find.byType(TextField).at(i), '50');
        }
        await t.tap(find.text('Publish'));
        if (n == 0) {
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          await t.tap(find.text('Retry post'));
        }
        await t.pumpAndSettle();
      }
      expect(ids.length, 3);
      expect(ids.first, ids[1]);
      expect(ids.last, isNot(ids.first));
    },
  );
  testWidgets(
    'Only compatible unreserved requests combine after confirmation',
    (t) async {
      final merged = <int>[];
      await launch(t, 768, (a, d) async {
        if (a == 'login') return {'token': 'test'};
        if (a == 'combine') merged.add(d['demandId']);
        return {
          ...snapshot('Repairer'),
          'orders': [
            {...order, 'demandId': 11},
          ],
          'demands': [
            {...demand, 'id': 11},
            {...demand, 'id': 12, 'minQuality': 'Ready'},
            {...demand, 'id': 13, 'owner': 2},
            {...demand, 'id': 14, 'round': 1},
            demand,
            {...demand, 'id': 10, 'kg': 5},
          ],
        };
      });
      await tapLabel(t, 'Sign in');
      await tapLabel(t, 'Demand');
      await t.tap(find.text('Combine requests').first);
      await t.pumpAndSettle();
      expect(find.textContaining('15 kg'), findsOneWidget);
      expect(merged, isEmpty);
      await tapLabel(t, 'Cancel');
      expect(merged, isEmpty);
      await t.tap(find.text('Combine requests').first);
      await t.pumpAndSettle();
      await tapLabel(t, 'Confirm merge');
      expect(merged, [10]);
    },
  );
  testWidgets('PET practice needs full stock; carrier cannot record recovery', (
    t,
  ) async {
    await launch(t, 360, (a, d) async {
      if (a == 'login') return {'token': 'test'};
      if (a == 'match') return preview;
      return {
        ...snapshot('Municipal'),
        'demands': [
          {...demand, 'round': 42},
        ],
        'orders': [
          {...order, 'owner': 2},
        ],
      };
    });
    await tapLabel(t, 'Sign in');
    await tapLabel(t, 'Orders');
    expect(find.text('Record recovery'), findsNothing);
    await tapLabel(t, 'PET demo');
    await tapLabel(t, 'Demand');
    await tapLabel(t, 'Match suppliers');
    expect(find.text('Book pickup'), findsNothing);
  });
  testWidgets(
    'Individual has 3 tabs, sees competitive pricing and immediate buyer matches',
    (t) async {
      await launch(t, 1280, (a, d) async {
        if (a == 'login') return {'token': 'test'};
        if (a == 'priceGuide') {
          return {
            'sufficient': true,
            'minPrice': 20,
            'maxPrice': 30,
            'suggestedPrice': 25,
            'sampleCount': 4,
            'supplyCount': 2,
            'demandCount': 2,
            'isDemoData': true,
          };
        }
        if (a == 'supply') {
          return {
            ...snapshot('Household'),
            'supplies': [
              {
                'id': 9,
                'owner': 1,
                'name': 'Home',
                'material': 'Plastics',
                'kg': 10,
                'price': 25,
                'location': 'Kukatpally, Hyderabad',
                'intent': 'Sell',
              },
            ],
            'createdSupply': {
              'id': 9,
              'material': 'Plastics',
              'kg': 10,
              'price': 25,
            },
            'buyerMatches': [
              {
                'demandId': 50,
                'buyerId': 8,
                'buyerName': 'Deccan Works',
                'buyerRole': 'Industry',
                'location': 'Balanagar, Hyderabad',
                'material': 'Plastics',
                'requiredKg': 25,
                'bookableKg': 10,
                'matchType': 'Partial',
                'offeredPrice': 28,
                'grossValue': 280,
                'distanceKm': 4.1,
                'transportCost': null,
                'transportKnown': false,
                'transportMode': 'Unknown transport',
                'netEarnings': null,
              },
            ],
          };
        }
        return {
          ...snapshot('Household'),
          'personal': {
            'salesEarnings': 500,
            'purchaseSpend': 120,
            'completedSales': 1,
            'completedPurchases': 1,
            'completedTransactions': 2,
            'soldKg': 20,
            'purchasedKg': 5,
            'recoveredKg': 20,
            'co2Kg': 0.0,
            'soldByMaterial': {'Plastics': 20},
            'purchasedByMaterial': {'Paper & Cardboard': 5},
          },
        };
      });
      await tapLabel(t, 'Sign in');
      // Only 3 main tabs for Individual/Household
      expect(find.text('Supply'), findsWidgets);
      expect(find.text('Demand'), findsWidgets);
      expect(find.text('Impact'), findsWidgets);
      expect(find.text('Trips'), findsNothing);
      expect(find.text('Orders'), findsNothing);

      // Impact shows personal stats
      await tapLabel(t, 'Impact');
      expect(find.text('₹500'), findsOneWidget);
      expect(find.text('₹120'), findsOneWidget);
      expect(find.text('20 kg confirmed recovered'), findsOneWidget);

      // Create supply shows competitive pricing and opens Matching buyers
      await tapLabel(t, 'Supply');
      await tapLabel(t, 'List material');
      await t.pumpAndSettle();
      expect(
        find.textContaining('Competitive range: ₹20 – ₹30/kg'),
        findsOneWidget,
      );
      await tapLabel(t, 'Use ₹25/kg');
      await t.enterText(
        find.widgetWithText(TextField, 'Quantity (kg)'),
        '10',
      );
      await tapLabel(t, 'Publish');
      expect(find.textContaining('Matching buyers'), findsOneWidget);
      expect(find.textContaining('Deccan Works'), findsOneWidget);
      expect(find.text('Send selling proposal'), findsOneWidget);
    },
  );
  testWidgets(
    'Collector has 3 tabs, inspects aggregated opportunity and views collector impact',
    (t) async {
      await launch(t, 1280, (a, d) async {
        if (a == 'login') return {'token': 'test'};
        if (a == 'collectorOpportunities') {
          return {
            'opportunities': [
              {
                'demandId': 77,
                'buyerId': 9,
                'buyerName': 'Deccan Paper Mills',
                'buyerRole': 'Industry',
                'location': 'Balanagar, Hyderabad',
                'material': 'Paper & Cardboard',
                'category': 'Paper & Cardboard',
                'minQuality': 'Any',
                'requiredKg': 100,
                'combinedKg': 100,
                'fulfillmentPct': 100,
                'supplierCount': 2,
                'suppliers': [
                  {
                    'supplyId': 11,
                    'owner': 2,
                    'name': 'Home A',
                    'location': 'Kukatpally, Hyderabad',
                    'material': 'Paper & Cardboard',
                    'quality': 'Sorted',
                    'availableKg': 60,
                    'takeKg': 60,
                    'unitPrice': 10,
                    'totalCost': 600,
                    'distanceKm': 4.1,
                  },
                  {
                    'supplyId': 12,
                    'owner': 3,
                    'name': 'Home B',
                    'location': 'Moosapet, Hyderabad',
                    'material': 'Paper & Cardboard',
                    'quality': 'Sorted',
                    'availableKg': 40,
                    'takeKg': 40,
                    'unitPrice': 10,
                    'totalCost': 400,
                    'distanceKm': 3.2,
                  },
                ],
                'offeredPrice': 18,
                'totalSupplierPayments': 1000,
                'expectedIndustryPayment': 1800,
                'grossSpread': 800,
                'estimatedDistanceKm': 7.3,
                'estimatedExpenses': 80,
                'expensesKnown': true,
                'aggregationNetEarnings': 720,
                'transportationFee': null,
                'transportationNetEarnings': null,
                'viable': true,
                'shortfalls': <String>[],
                'priorDeliveries': 2,
                'isRecurringPartner': true,
                'tripId': null,
              },
            ],
            'collectionRequests': <J>[],
          };
        }
        return {
          ...snapshot('Collector'),
          'collector': {
            'earnings': 720,
            'expenses': 80,
            'netEarnings': 640,
            'transportedKg': 100,
            'completedCollections': 2,
            'recurringPartners': 1,
            'partnerDeliveries': {'Deccan Paper Mills': 2},
            'byMaterial': {'Paper & Cardboard': 100},
          },
        };
      });
      await tapLabel(t, 'Sign in');
      expect(find.text('Opportunities'), findsWidgets);
      expect(find.text('Trips'), findsWidgets);
      expect(find.text('Impact'), findsWidgets);
      expect(find.text('Supply'), findsNothing);
      expect(find.text('Demand'), findsNothing);
      expect(find.text('Orders'), findsNothing);

      expect(find.textContaining('Deccan Paper Mills'), findsOneWidget);
      expect(find.textContaining('100% fulfilled'), findsOneWidget);
      expect(
        find.textContaining('Recurring industry relationship'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Aggregation net earnings: ₹720'),
        findsOneWidget,
      );

      await tapLabel(t, 'Inspect & accept opportunity');
      expect(
        find.textContaining('Adjust supplier cluster'),
        findsOneWidget,
      );
      await tapLabel(t, 'Request agreement');

      await tapLabel(t, 'Impact');
      expect(find.text('₹720'), findsOneWidget);
      expect(find.text('100 kg transported'), findsOneWidget);
      expect(find.text('1 recurring partners'), findsOneWidget);
    },
  );

  testWidgets(
    'ProfilePage opens and demo walkthrough banner can step, skip and restart',
    (t) async {
      await launch(t, 1280, (a, d) async {
        if (a == 'login') return {'token': 'test'};
        return {...snapshot('Household'), 'judging': true};
      });
      await tapLabel(t, 'Sign in');
      expect(find.textContaining('Demo Guide ('), findsOneWidget);
      await tapLabel(t, 'Next tip');
      expect(find.textContaining('Step 2 of 3'), findsOneWidget);
      await tapLabel(t, 'Skip');
      expect(find.textContaining('Demo Guide ('), findsNothing);

      await t.tap(find.byTooltip('My profile'));
      await t.pumpAndSettle();
      expect(find.text('Profile & Settings'), findsOneWidget);
      expect(find.text('Account & Location Details'), findsOneWidget);
      await t.drag(find.byType(ListView).last, const Offset(0, -600));
      await t.pumpAndSettle();
      expect(find.text('Notifications & Privacy'), findsOneWidget);
      await tapLabel(t, 'Restart guide');
      await t.pumpAndSettle();
      expect(find.textContaining('Demo Guide ('), findsOneWidget);
    },
  );

  testWidgets(
    'Listing detail dialog distinguishes AI-detected, supplier-confirmed and unknown specs',
    (t) async {
      await launch(t, 1280, (a, d) async {
        if (a == 'login') return {'token': 'test'};
        return {
          ...snapshot('Industry'),
          'ownerCompletedOrders': {'2': 3},
          'reservedBySupply': {'101': 5},
          'supplies': [
            {
              'id': 101,
              'owner': 2,
              'name': 'Green Homes',
              'sellerRole': 'Household',
              'material': 'Plastics',
              'listingTitle': 'Sorted PET bottles',
              'kg': 25,
              'originalKg': 30,
              'price': 24,
              'unit': 'kg',
              'quality': 'Sorted',
              'location': 'Kukatpally, Hyderabad',
              'probableSubtype': 'PET',
              'visibleCondition': 'Clean, labels intact',
              'packaging': 'Tied sacks',
              'negotiable': true,
              'aiFields': ['probableSubtype'],
              'confirmedFields': ['quality', 'packaging', 'visibleCondition'],
            },
          ],
        };
      });
      await tapLabel(t, 'Sign in');
      await t.scrollUntilVisible(
        find.text('Details'),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('Supply')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('5 kg reserved'), findsOneWidget);
      expect(find.text('3 completed orders'), findsOneWidget);
      await tapLabel(t, 'Details');
      expect(find.text('AI-detected'), findsWidgets);
      expect(find.text('Supplier-confirmed'), findsWidgets);
      expect(find.text('Unknown'), findsWidgets);
      expect(find.textContaining('Tied sacks'), findsOneWidget);
      expect(find.text('3 completed orders'), findsWidgets);
      await tapLabel(t, 'Close');
    },
  );
}
