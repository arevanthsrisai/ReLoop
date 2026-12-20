import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reloop_flutter/main.dart';

import 'circularity_test.dart'
    show launch, snapshot, order, part, demand, preview;
import 'exchange_test.dart' show tapLabel;

const job = <String, dynamic>{
  'id': 13,
  'revision': 3,
  'status': 'Open',
  'material': 'PET',
  'kg': 6,
  'volume': 40,
  'cost': 80,
  'payer': 'buyer',
  'location': 'Hyderabad',
  'deliveryMethod': 'ReLoop',
  'quotes': [],
  'parts': [part],
  'approved': [],
  'buyerId': 5,
  'km': 10,
};
void main() {
  testWidgets(
    'Transporter registration captures fleet and profile keeps edited phone',
    (t) async {
      J? registered, saved;
      await launch(t, 360, (a, p) async {
        if (a == 'register') {
          registered = p;
          return {'token': 'test'};
        }
        if (a == 'profile') saved = p;
        return {
          ...snapshot('Transporter'),
          'user': {'id': 1, ...?registered, ...?saved},
        };
      });
      Future<void> fill(String label, String value) async {
        final f = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == label,
        );
        await t.ensureVisible(f);
        await t.enterText(f, value);
        await t.pumpAndSettle();
      }

      await tapLabel(t, 'Create an account');
      await tapLabel(t, 'Individual / Household');
      await tapLabel(t, 'Transporter');
      await fill('Name or organisation', 'Van operator');
      await fill('City', 'Hyderabad');
      await fill('Vehicle type', 'Mini truck');
      await fill('Contact phone', '9876543210');
      await fill('Maximum weight (kg)', '800');
      await fill('Maximum volume (litres)', '550');
      await fill('Service radius (km)', '25');
      await tapLabel(t, 'Plastics');
      await tapLabel(t, 'Create account');
      expect(registered, containsPair('vehicleCapacity', 800));
      expect(registered, containsPair('volume', 550));
      expect(registered?['materials'], ['Plastics']);
      expect(registered?['available'], true);
      await tapLabel(t, 'Profile');
      await fill('Contact phone', '9876543211');
      await tapLabel(t, 'Available for jobs');
      final list = find
          .descendant(
            of: find.byType(ProfilePage),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(
        find.text('Save profile changes'),
        300,
        scrollable: list,
      );
      await tapLabel(t, 'Save profile changes');
      expect(saved?['phone'], '9876543211');
      expect(saved?['available'], false);
      expect(saved?['radius'], 25);
    },
  );
  testWidgets(
    'Transporter quotes by revision, tracks expenses and never buys inventory',
    (t) async {
      final calls = <(String, J)>[];
      await launch(t, 360, (a, p) async {
        calls.add((a, p));
        if (a == 'login') return {'token': 'example'};
        return {
          ...snapshot('Transporter'),
          'freight': [job],
          'orders': [
            {
              ...order,
              'deliveryMethod': 'ReLoop',
              'payer': 'buyer',
              'expense': 10,
              'km': 8,
              'owner': 2,
              'parts': [
                {...part, 'owner': 3},
              ],
            },
          ],
        };
      });
      await tapLabel(t, 'Sign in');
      expect(find.text('Supply'), findsNothing);
      expect(find.text('Make offer'), findsNothing);
      await tapLabel(t, 'Make quote');
      await t.enterText(
        find.widgetWithText(TextFormField, 'Total quote (₹)'),
        '75',
      );
      await tapLabel(t, 'Send quote');
      expect(calls.last.$1, 'freightQuote');
      expect(calls.last.$2, containsPair('cost', 75));
      expect(calls.last.$2, containsPair('revision', 3));
      expect(calls.last.$2, containsPair('jobId', 13));
      await tapLabel(t, 'Earnings');
      expect(find.text('Net ₹40'), findsOneWidget);
      await tapLabel(t, 'Record expenses');
      await t.enterText(
        find.widgetWithText(TextFormField, 'Trip expenses (₹)'),
        '15',
      );
      await tapLabel(t, 'Save expenses');
      expect(calls.last.$1, 'recordExpense');
      expect(calls.last.$2, containsPair('orderId', 7));
      expect(calls.last.$2, containsPair('expense', 15));
      await tapLabel(t, 'Profile');
      expect(find.text('Profile & Settings'), findsOneWidget);
    },
  );
  testWidgets(
    'Direct demand asks for approvals without fees or legacy booking',
    (t) async {
      final calls = <(String, J)>[];
      await launch(t, 1280, (a, p) async {
        calls.add((a, p));
        if (a == 'login') return {'token': 'example'};
        if (a == 'match') return preview;
        return {
          ...snapshot('Industry'),
          'demands': [
            {...demand, 'deliveryMethod': 'Seller delivery'},
          ],
        };
      });
      await tapLabel(t, 'Sign in');
      await tapLabel(t, 'Demand');
      await tapLabel(t, 'Match suppliers');
      await tapLabel(t, 'Request agreement');
      expect(calls.last.$1, 'requestTransport');
      expect(calls.last.$2, containsPair('deliveryMethod', 'Seller delivery'));
      expect(calls.last.$2, containsPair('cost', 0));
      expect(calls.last.$2['parts'], preview['parts']);
    },
  );
  testWidgets('Supplier selects a quote then approves its new revision', (
    t,
  ) async {
    final calls = <(String, J)>[];
    await launch(t, 1280, (a, p) async {
      calls.add((a, p));
      if (a == 'login') return {'token': 'example'};
      return {
        ...snapshot('Household'),
        'freight': [
          {
            ...job,
            'quotes': [
              {'name': 'Van', 'carrier': 8, 'cost': 90},
            ],
            if (a == 'freightSelect') ...{
              'carrier': 8,
              'revision': 4,
              'cost': 90,
            },
          },
        ],
      };
    });
    await tapLabel(t, 'Sign in');
    await tapLabel(t, 'Select quote');
    expect(calls.last.$1, 'freightSelect');
    expect(calls.last.$2, containsPair('carrier', 8));
    await tapLabel(t, 'Approve ₹90');
    expect(calls.last.$1, 'freightApprove');
    expect(calls.last.$2, containsPair('revision', 4));
  });
  testWidgets(
    'Individual requests standalone multi-pickup transport without an order',
    (t) async {
      final calls = <(String, J)>[];
      await launch(t, 1280, (a, p) async {
        calls.add((a, p));
        if (a == 'login') return {'token': 'example'};
        return snapshot('Household');
      });
      await tapLabel(t, 'Sign in');
      await tapLabel(t, 'Request transport');
      await t.enterText(
        find.widgetWithText(TextFormField, 'Weight (kg)').first,
        '12',
      );
      await tapLabel(t, 'Add pickup stop');
      await t.enterText(
        find.widgetWithText(TextFormField, 'Weight (kg)').last,
        '8',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Load volume (litres)'),
        '90',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Transport budget (₹, optional)'),
        '140',
      );
      await tapLabel(t, 'Request transport');
      expect(calls.last.$1, 'requestTransport');
      expect(calls.last.$2['standalone'], true);
      expect(calls.last.$2['payer'], 'requester');
      expect(calls.last.$2['volume'], 90);
      expect(calls.last.$2['cost'], 140);
      expect((calls.last.$2['pickups'] as List), hasLength(2));
    },
  );
  testWidgets('Supplier arranges transport directly from own supply listing', (
    t,
  ) async {
    final calls = <(String, J)>[];
    await launch(t, 1280, (a, p) async {
      calls.add((a, p));
      if (a == 'login') return {'token': 'example'};
      return {
        ...snapshot('Household'),
        'supplies': [
          {
            'id': 41,
            'owner': 1,
            'name': 'Household',
            'material': 'PET',
            'kg': 15,
            'unit': 'kg',
            'price': 20,
            'location': 'Hyderabad',
          },
        ],
      };
    });
    await tapLabel(t, 'Sign in');
    await t.scrollUntilVisible(
      find.text('Arrange transport'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('Supply')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tapLabel(t, 'Arrange transport');
    await t.enterText(
      find.widgetWithText(TextFormField, 'Load volume (litres)'),
      '60',
    );
    await tapLabel(t, 'Request transport');
    expect(calls.last.$1, 'requestTransport');
    expect(calls.last.$2['standalone'], isNull);
    expect(calls.last.$2['payer'], 'supplier');
    expect(calls.last.$2['parts'], [
      {'id': 41, 'kg': 15},
    ]);
  });
}
