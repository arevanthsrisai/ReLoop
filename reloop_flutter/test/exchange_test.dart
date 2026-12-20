import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reloop_flutter/main.dart';
import 'package:reloop_flutter/brand.dart';

void main() {
  testWidgets('Simple sign up with business and logistics specialisms', (
    t,
  ) async {
    await t.pumpWidget(MaterialApp(theme: loopTheme(), home: const Exchange()));
    await tapLabel(t, 'Create an account');
    await tapLabel(t, 'Individual / Household');
    expect(find.text('Business / Industry'), findsOneWidget);
    expect(find.text('Collector / Logistics'), findsOneWidget);
    expect(find.text('Recycler'), findsNothing);
    await tapLabel(t, 'Business / Industry');
    await tapLabel(t, 'Industry');
    expect(find.text('Recycler'), findsOneWidget);
    expect(find.text('Manufacturer'), findsOneWidget);
  });
  for (final width in [360.0, 1280.0]) {
    testWidgets('Recycler navigates offers and logistics at $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final calls = <(String, J)>[];
      final lot = {
        'material': 'PET',
        'kg': 20,
        'price': 15,
        'name': 'Seller',
        'owner': 2,
        'id': 3,
        'location': 'Guntur',
        'hub': 'West',
      };
      final snapshot = {
        'user': {
          'name': 'Buyer',
          'id': 1,
          'role': 'Recycler',
          'location': 'Guntur',
        },
        'supplies': [lot],
        'demands': [
          {...lot, 'owner': 1, 'id': 4},
        ],
        'trips': [],
        'history': [],
        'offers': [],
        'orders': [],
        'communityKg': 42,
      };
      await t.pumpWidget(
        MaterialApp(
          theme: loopTheme(),
          home: Exchange(
            exchange: (a, d) async {
              calls.add((a, d));
              if (a == 'login') return {'token': 'abc'};
              if (a == 'match') {
                return {
                  'parts': [lot],
                  'left': 0,
                  'solo': 180,
                  'options': [
                    {
                      'name': 'Buyer pickup',
                      'id': -1,
                      'score': 90,
                      'cost': 45,
                      'km': 0,
                    },
                    {
                      'name': 'Seller delivery',
                      'id': -2,
                      'score': 85,
                      'cost': 60,
                      'km': 0,
                    },
                  ],
                };
              }
              return snapshot;
            },
          ),
        ),
      );
      Future<void> tap(String label) async {
        final f = find.text(label).last;
        await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap('Sign in');
      await t.scrollUntilVisible(
        find.text('Make offer'),
        150,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('Supply')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap('Make offer');
      expect(find.textContaining('₹15/kg'), findsWidgets);
      await tap('Buyer pickup');
      await tap('ReLoop transport');
      await t.enterText(
        find.widgetWithText(TextFormField, 'Load volume (litres)'),
        '80',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Transport budget (₹, optional)'),
        '66',
      );
      await tap('Send offer');
      expect(calls.last.$1, 'bid');
      expect(calls.last.$2['cost'], 66);
      await tap('Demand');
      await t.drag(
        find.byKey(const PageStorageKey('Demand')),
        const Offset(0, -240),
      );
      await t.pumpAndSettle();
      await tapLabel(t, 'Match suppliers');
      await t.enterText(find.byType(TextField).last, '75');
      await tap('Book pickup');
      expect(calls.last.$1, 'accept');
      expect(calls.last.$2['tripId'], -1);
      expect(calls.last.$2['pickupCost'], 75);
      expect(find.text('Order booked. See Orders for pickup.'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await tap('Match suppliers');
      await tap('Book delivery');
      expect(calls.last.$2['tripId'], -2);
      expect(calls.last.$2.containsKey('pickupCost'), false);
      await tap('Impact');
      expect(find.textContaining('42 kg'), findsWidgets);
      await t.tap(find.byTooltip('Profile'));
      await t.pumpAndSettle();
      await tap('Edit profile');
      await t.enterText(find.byType(TextField).last, 'Tirupati');
      await tap('Save profile');
      expect(calls.last.$2['location'], 'Tirupati');
    });
  }

  test('Valuation uses only active asks for the chosen material', () {
    expect(
      estimate(
        [
          {'material': 'PET', 'price': 10, 'kg': 3},
          {'material': 'PET', 'price': 20, 'kg': 7},
          {'material': 'PET', 'price': 200, 'kg': 0},
          {'material': 'Steel', 'price': 80, 'kg': 9},
        ],
        'PET',
        4,
      ),
      contains('₹60 for 4 kg'),
    );
    expect(estimate([], 'Steel', 4), contains('No active'));
  });
  final lot = <String, dynamic>{
    'id': 3,
    'owner': 1,
    'material': 'PET',
    'kg': 10,
    'price': 12,
    'location': 'Guntur',
    'name': 'Seller',
    'cadence': 'Weekly',
    'nextDue': '2020-10-20T12:00:00Z',
    'hub': 'Park',
  };
  final offer = <String, dynamic>{
    'id': 4,
    'owner': 2,
    'seller': 1,
    'supplyId': 3,
    'material': 'PET',
    'buyer': 'Buyer',
    'kg': 5,
    'price': 10,
    'status': 'Pending',
    'cost': 25,
  };
  final order = <String, dynamic>{
    ...lot,
    'carrier': 1,
    'trip': 'Van',
    'cost': 75,
    'solo': 180,
    'parts': [lot],
    'status': 'Delivered',
    'demandId': 5,
    'updated': '2026-05-15',
  };
  late List<(String, J)> calls;
  Future<void> start(WidgetTester t, J data) async {
    calls = [];
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 850);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      MaterialApp(
        theme: loopTheme(),
        home: Exchange(
          exchange: (a, d) async {
            calls.add((a, d));
            if (a == 'login') return {'token': 'example'};
            return {
              'user': {
                'id': 1,
                'name': 'Seller',
                'location': 'Guntur',
                'role': 'Industry',
              },
              'supplies': [lot],
              'history': [lot],
              'demands': [],
              'trips': [],
              'offers': [],
              'orders': [],
              ...data,
            };
          },
        ),
      ),
    );
    await tapLabel(t, 'Sign in');
  }

  testWidgets(
    'Camera suggestions disclose the provider and allow manual correction',
    (t) async {
      ImageSource? source;
      J? posted;
      await t.pumpWidget(
        MaterialApp(
          theme: loopTheme(),
          home: Exchange(
            pickPhoto: (s) async {
              source = s;
              return XFile.fromData(
                Uint8List.fromList([1, 2, 3]),
                mimeType: 'image/jpeg',
              );
            },
            exchange: (a, p) async {
              if (a == 'login') return {'token': 'test'};
              if (a == 'scan') {
                return {
                  'items': [
                    {
                      'materialCategory': 'Glass',
                      'listingTitle': 'Jar',
                      'visibleCondition': 'Clean',
                    },
                  ],
                  'source': 'Groq',
                };
              }
              if (a == 'supply') posted = p;
              return {
                'user': {
                  'id': 1,
                  'role': 'Commercial',
                  'name': 'Shop',
                  'location': 'Hyderabad',
                },
                'supplies': [],
                'demands': [],
                'trips': [],
                'orders': [],
              };
            },
          ),
        ),
      );
      for (final label in ['Sign in', 'List material', 'Take photo']) {
        await tapLabel(t, label);
      }
      expect(source, ImageSource.camera);
      expect(find.textContaining('Source: Groq'), findsOneWidget);
      await tapLabel(t, 'Glass');
      await tapLabel(t, 'Metals');
      await t.enterText(find.byType(TextField).at(0), '5');
      await t.enterText(find.byType(TextField).at(1), '10');
      await tapLabel(t, 'Publish');
      expect(posted?['material'], 'Metals');
      expect(posted?['requestId'], isA<String>());
    },
  );
  testWidgets('Seller counters and manages recurring supply', (t) async {
    await start(t, {
      'offers': [offer],
    });
    await tapLabel(t, 'Counter');
    await t.enterText(find.byType(TextField).last, '13');
    await tapLabel(t, 'Send counteroffer');
    expect(calls.last.$1, 'counter');
    expect(calls.last.$2['price'], 13);
    expect(calls.last.$2['offerId'], 4);
    await tapLabel(t, 'Offers');
    await tapLabel(t, 'My listing history');
    await tapLabel(t, 'Renew listing');
    await tapLabel(t, 'Renew listing');
    expect(calls.last.$1, 'renew');
    expect(calls.last.$2['id'], 3);
    await tapLabel(t, 'My listing history');
    await tapLabel(t, 'Edit listing');
    await t.enterText(find.byType(TextField).first, '11');
    await tapLabel(t, 'Save listing');
    expect(find.text('Only 10 kg available'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '9');
    await tapLabel(t, 'Save listing');
    expect(calls.last.$1, 'edit');
    expect(calls.last.$2['kg'], 9);
    await tapLabel(t, 'Close post');
    await tapLabel(t, 'Close post');
    expect(calls.last.$2['kind'], 'supplies');
  });
  testWidgets('Buyer declines a counteroffer', (t) async {
    await start(t, {
      'offers': [
        {...offer, 'owner': 1, 'seller': 2, 'status': 'Countered'},
      ],
    });
    await tapLabel(t, 'Decline');
    expect(calls.last.$1, 'decideOffer');
    expect(calls.last.$2['shortlist'], false);
  });
  testWidgets('Supply posts hub, frequency and positive fee', (t) async {
    await start(t, {});
    await tapLabel(t, 'List material');
    Future<void> fill(String label, String text) async {
      final control = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      await t.ensureVisible(control);
      await t.enterText(control, text);
      await t.pumpAndSettle();
    }

    expect(find.text('Take photo'), findsOneWidget);
    await tapLabel(t, 'Mixed');
    await tapLabel(t, 'Sorted');
    await fill('Quantity (kg)', '6');
    await fill('Asking price (₹/kg)', '12');
    expect(find.textContaining('Estimated value: ₹72'), findsOneWidget);
    await tapLabel(t, 'More details');
    await tapLabel(t, 'Once');
    await tapLabel(t, 'Weekly');
    await fill('Pickup hub (optional)', 'Park');
    await fill('Delivery fee (₹, optional)', '42');
    await tapLabel(t, 'Publish');
    expect(calls.last.$1, 'supply');
    expect(calls.last.$2['quality'], 'Sorted');
    expect(calls.last.$2['hub'], 'Park');
    expect(calls.last.$2['deliveryCost'], 42);
    expect(calls.last.$2['cadence'], 'Weekly');
  });
  testWidgets('Shortlisted offers are actionable for sellers', (t) async {
    await start(t, {
      'offers': [
        {...offer, 'status': 'Shortlisted'},
      ],
    });
    expect(find.text('Accept offer'), findsOneWidget);
    await tapLabel(t, 'Accept offer');
    await tapLabel(t, 'Confirm order');
    expect(calls.last.$1, 'agree');
    expect(calls.last.$2['offerId'], 4);
  });
  testWidgets('Locked judging collector cannot confirm for another carrier', (
    t,
  ) async {
    await start(t, {
      'locked': true,
      'judging': true,
      'orders': [
        {...order, 'status': 'Accepted', 'carrier': 2},
      ],
    });
    await tapLabel(t, 'Orders');
    expect(find.text('Confirm pickup'), findsNothing);
    await t.tap(find.byTooltip('Profile'));
    await t.pumpAndSettle();
    expect(find.text('Edit profile'), findsNothing);
  });
  testWidgets('Only private demo permits replay; delivered impact is charted', (
    t,
  ) async {
    await start(t, {
      'orders': [order],
    });
    await tapLabel(t, 'Impact');
    expect(find.text('Repeat PET demo'), findsNothing);
    expect(find.text('Delivered weight by material'), findsOneWidget);
    await tapLabel(t, 'PET demo');
    await tapLabel(t, 'Repeat PET demo');
    await tapLabel(t, 'Repeat PET demo');
    expect(calls.last.$1, 'replay');
    expect(calls.last.$2['demo'], true);
  });
  testWidgets(
    'AI Image Insights shows controlled question chips and caches answers',
    (t) async {
      var insightCalls = 0;
      final pngBytes = Uint8List.fromList([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
        0,
        0,
        0,
        13,
        73,
        72,
        68,
        82,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        1,
        8,
        6,
        0,
        0,
        0,
        31,
        21,
        196,
        137,
        0,
        0,
        0,
        13,
        73,
        68,
        65,
        84,
        120,
        156,
        99,
        248,
        207,
        192,
        80,
        15,
        0,
        4,
        133,
        1,
        128,
        132,
        169,
        140,
        33,
        0,
        0,
        0,
        0,
        73,
        69,
        78,
        68,
        174,
        66,
        96,
        130,
      ]);
      await t.pumpWidget(
        MaterialApp(
          theme: loopTheme(),
          home: Exchange(
            pickPhoto: (_) async => XFile.fromData(
              pngBytes,
              mimeType: 'image/png',
              name: 'pet.png',
            ),
            exchange: (a, p) async {
              if (a == 'login') return {'token': 'test'};
              if (a == 'uploadImage') return {'imageId': 77, 'image': 'db:77'};
              if (a == 'scan') {
                return {
                  'items': [
                    {
                      'materialCategory': 'Plastics',
                      'listingTitle': 'Clear PET bottles',
                      'visibleCondition': 'Clean and dry',
                      'recommendedUnit': 'kg',
                    },
                  ],
                  'source': 'Groq',
                };
              }
              if (a == 'imageInsight') {
                insightCalls++;
                return {
                  'questionKey': p['questionKey'],
                  'question': 'What is this?',
                  'summary': 'Clear PET beverage bottles ready for recycling.',
                  'bullets': ['Keep caps separated if requested by buyer.'],
                  'recommendedActions': ['create_listing', 'find_buyers'],
                };
              }
              return {
                'user': {
                  'id': 1,
                  'role': 'Household',
                  'name': 'Home',
                  'location': 'Hyderabad',
                },
                'supplies': [],
                'demands': [],
                'trips': [],
                'offers': [],
                'orders': [],
                'hubs': [],
                'freight': [],
                'recurringProfiles': [],
                'partnerships': [],
              };
            },
          ),
        ),
      );
      await tapLabel(t, 'Sign in');
      await tapLabel(t, 'Identify item');
      await tapLabel(t, 'Scan a photo');
      expect(find.text('AI Image Insights'), findsOneWidget);
      expect(find.text('What is this?'), findsOneWidget);
      expect(find.text('Is it valuable?'), findsOneWidget);
      await tapLabel(t, 'What is this?');
      expect(
        find.text('Clear PET beverage bottles ready for recycling.'),
        findsOneWidget,
      );
      expect(insightCalls, 1);
      await tapLabel(t, 'What is this?');
      expect(insightCalls, 1);
      await tapLabel(t, 'Cancel');
    },
  );
}

Future<void> tapLabel(WidgetTester t, String label) async {
  final f = find.text(label).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}
