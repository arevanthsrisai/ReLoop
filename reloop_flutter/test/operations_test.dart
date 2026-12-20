import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reloop_flutter/main.dart';

import 'circularity_test.dart'
    show launch, snapshot, order, part, demand, impact, preview;
import 'exchange_test.dart' show tapLabel;

final secure = <String, dynamic>{
  ...order,
  'owner': 2,
  'carrier': 3,
  'secureHandoff': true,
  'status': 'Accepted',
};
final pooled = <String, dynamic>{
  ...secure,
  'parts': [
    part,
    {...part, 'owner': 4},
  ],
};

void main() {
  late List<(String, J)> calls;
  Future<void> start(
    WidgetTester t,
    J data, {
    String role = 'Household',
    double width = 768,
  }) async {
    calls = [];
    await launch(t, width, (a, d) async {
      calls.add((a, d));
      if (a == 'login') return {'token': 'test'};
      if (a == 'match') return data['preview'] ?? preview;
      return {...snapshot(role), ...data, if (a == 'markRead') 'unread': 0};
    });
    await tapLabel(t, 'Sign in');
  }

  Future<void> showOrder(WidgetTester t, J o, {J data = const {}}) async {
    await start(
      t,
      {
        'orders': [o],
        ...data,
      },
      role: 'Industry',
    );
    await tapLabel(t, 'Orders');
  }

  testWidgets('Supplier issues pickup code, not collection or cancellation', (
    t,
  ) async {
    await showOrder(t, secure);
    expect(find.text('Confirm pickup'), findsNothing);
    expect(find.text('Cancel order'), findsNothing);
    await tapLabel(t, 'Issue pickup code');
    expect(calls.last.$1, 'issueCode');
    expect(calls.last.$2['orderId'], 7);
    expect(calls.last.$2['stage'], 'pickup');
  });
  testWidgets('Carrier must enter pickup code; never sees issuer secret', (
    t,
  ) async {
    await showOrder(t, {
      ...secure,
      'carrier': 1,
      'parts': [
        {...part, 'owner': 4},
      ],
      'handoffCode': '001234',
    });
    expect(find.textContaining('001234'), findsNothing);
    expect(find.text('Issue pickup code'), findsNothing);
    expect(find.text('Report failed pickup'), findsOneWidget);
    await tapLabel(t, 'Confirm pickup');
    await tapLabel(t, 'Confirm pickup');
    expect(calls.last.$1, 'snapshot');
    await t.enterText(find.byType(TextField).first, '001234');
    await tapLabel(t, 'Confirm pickup');
    expect(calls.last.$1, 'pickup');
    expect(calls.last.$2['code'], '001234');
  });
  testWidgets('Only buyer issues a pooled pickup code', (t) async {
    await showOrder(t, {...pooled, 'owner': 1, 'handoffCode': '000042'});
    expect(find.textContaining('000042'), findsOneWidget);
    await tapLabel(t, 'Cancel order');
    await tapLabel(t, 'Keep order');
    expect(calls.last.$1, 'snapshot');
    await tapLabel(t, 'Cancel order');
    await tapLabel(t, 'Cancel order');
    expect(calls.last.$1, 'cancel');
  });
  testWidgets('Pooled supplier can dispute but cannot issue pickup', (t) async {
    await showOrder(t, pooled);
    expect(find.text('Issue pickup code'), findsNothing);
    await tapLabel(t, 'Open dispute');
    await tapLabel(t, 'Open dispute');
    expect(calls.last.$1, 'dispute');
  });
  testWidgets('Buyer verifies delivery and enters actual weight', (t) async {
    await showOrder(t, {...secure, 'owner': 1, 'status': 'Collected'});
    expect(find.text('Issue delivery code'), findsNothing);
    expect(find.text('Reject delivery'), findsOneWidget);
    await tapLabel(t, 'Confirm delivery');
    await t.enterText(find.byType(TextField).first, '000891');
    await t.enterText(find.byType(TextField).last, '7');
    await tapLabel(t, 'Confirm delivery');
    expect(calls.last.$1, 'snapshot');
    await t.enterText(find.byType(TextField).last, '4');
    await tapLabel(t, 'Confirm delivery');
    expect(calls.last.$1, 'deliver');
    expect(calls.last.$2['code'], '000891');
    expect(calls.last.$2['receivedKg'], 4);
  });
  testWidgets('Delivery code comes from carrier', (t) async {
    await showOrder(t, {...secure, 'carrier': 1, 'status': 'Collected'});
    await tapLabel(t, 'Issue delivery code');
    expect(calls.last.$2['stage'], 'deliver');
    expect(find.text('Reject delivery'), findsNothing);
  });
  testWidgets('Failed pickup rescheduled in local time and submitted UTC', (
    t,
  ) async {
    await showOrder(t, {...secure, 'owner': 1, 'status': 'Failed'});
    await tapLabel(t, 'Reschedule pickup');
    await t.enterText(find.byType(TextField).first, '2020-01-01 10:00');
    await tapLabel(t, 'Save schedule');
    expect(calls.last.$1, 'snapshot');
    final future = DateTime.now().add(const Duration(days: 2));
    final value = future.toString().substring(0, 16);
    await t.enterText(find.byType(TextField).first, value);
    await tapLabel(t, 'Save schedule');
    expect(calls.last.$1, 'reschedule');
    expect(
      calls.last.$2['schedule'],
      DateTime.parse(value).toUtc().toIso8601String(),
    );
  });
  testWidgets('Unread notifications are explicitly acknowledged', (t) async {
    await start(t, {
      'unread': 1,
      'notifications': ['One', 'Two'],
    });
    await tapLabel(t, 'Notifications (1)');
    await tapLabel(t, 'Mark all as read');
    expect(calls.last.$1, 'markRead');
    expect(find.text('Notifications (0)'), findsOneWidget);
  });
  testWidgets('Passport shows repeated events and rejected weight', (t) async {
    await showOrder(t, {
      ...secure,
      'status': 'Rejected',
      'rejectedKg': 6,
      'events': [
        for (final type in ['Failed', 'Rebooked', 'Failed', 'Rejected'])
          {'type': type, 'at': '2026-05-02T12:00:00Z'},
      ],
    });
    await tapLabel(t, 'View passport');
    expect(find.text('Failed'), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('6 kg rejected'),
      ),
      findsOneWidget,
    );
  });
  testWidgets('Buyer can record refurbishment and see separated outcomes', (
    t,
  ) async {
    await showOrder(
      t,
      order,
      data: {
        'impact': {
          ...impact,
          'refurbishedKg': 2,
          'disposedKg': 3,
          'rejectedKg': 1,
        },
      },
    );
    await tapLabel(t, 'Record recovery');
    await tapLabel(t, 'Recycle');
    expect(find.text('Dispose'), findsOneWidget);
    await tapLabel(t, 'Refurbish');
    await tapLabel(t, 'Confirm recovery');
    expect(calls.last.$2['method'], 'Refurbish');
    await tapLabel(t, 'Impact');
    expect(find.text('Refurbished'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Outside recovery'),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('Impact')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining('3 kg disposed'), findsOneWidget);
  });

  final future = DateTime.now()
      .add(const Duration(days: 2))
      .toString()
      .substring(0, 16);
  final stamp = DateTime.parse(future).toUtc().toIso8601String();
  final hub = <String, dynamic>{
    'id': 12,
    'name': 'East depot',
    'location': 'Hyderabad',
    'owner': 9,
    'material': 'PET',
    'kg': 24,
    'capacity': 40,
    'target': 30,
    'value': 240,
    'handlingCost': 100,
    'scheduledAt': stamp,
    'buyers': 1,
    'viable': false,
  };
  final lot = <String, dynamic>{...part, 'material': 'PET'};
  Future<void> fill(WidgetTester t, String label, String value) async {
    final f = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await t.ensureVisible(f);
    await t.enterText(f, value);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Hub uses existing owned stock and previews proportional handling',
    (t) async {
      await start(t, {
        'hubs': [hub],
        'supplies': [
          lot,
          {...lot, 'owner': 2, 'id': 5},
          {...lot, 'id': 6, 'hubId': 10},
          {...lot, 'id': 7, 'kg': 30},
        ],
      });
      await tapLabel(t, 'Collection hubs');
      expect(find.text('Create hub'), findsNothing);
      expect(find.textContaining('East depot'), findsOneWidget);
      await tapLabel(t, 'Join hub');
      expect(find.textContaining('₹20.00'), findsOneWidget);
      expect(find.textContaining('Lot #5'), findsNothing);
      expect(find.textContaining('Lot #6'), findsNothing);
      expect(find.textContaining('Lot #7'), findsNothing);
      await tapLabel(t, 'Confirm join');
      expect(calls.last.$1, 'joinHub');
      expect(calls.last.$2['hubId'], 12);
      expect(calls.last.$2['id'], 4);
    },
  );
  testWidgets('Leave a joined lot without creating a copy', (t) async {
    await start(t, {
      'hubs': [hub],
      'supplies': [
        {...lot, 'hubId': 12},
      ],
    });
    await tapLabel(t, 'Collection hubs');
    expect(find.text('Join hub'), findsNothing);
    expect(find.textContaining('₹25.00'), findsOneWidget);
    await tapLabel(t, 'Leave hub');
    await tapLabel(t, 'Confirm leave');
    expect(calls.last.$1, 'leaveHub');
    expect(calls.last.$2['id'], 4);
  });
  testWidgets('Municipal coordinator creates a UTC scheduled hub', (t) async {
    await start(t, {}, role: 'Municipal');
    await tapLabel(t, 'Collection hubs');
    await tapLabel(t, 'Create hub');
    await fill(t, 'Hub name', 'East depot');
    await fill(t, 'Target (kg)', '30');
    await fill(t, 'Capacity (kg)', '20');
    await fill(t, 'Handling cost (₹)', '100');
    await fill(t, 'Collection time', future);
    await tapLabel(t, 'Create hub');
    expect(calls.last.$1, 'snapshot');
    await fill(t, 'Capacity (kg)', '40');
    await tapLabel(t, 'Create hub');
    expect(calls.last.$1, 'createHub');
    for (final key in [
      'name',
      'location',
      'material',
      'target',
      'capacity',
      'handlingCost',
      'scheduledAt',
    ]) {
      expect(calls.last.$2[key], key == 'material' ? 'Floral Waste' : hub[key]);
    }
  });
  testWidgets(
    'Demand deadline and trip operating inputs are optional and typed',
    (t) async {
      await start(t, {}, role: 'Aggregator');
      await tapLabel(t, 'New request');
      await fill(t, 'Quantity (kg)', '5');
      await fill(t, 'Buyer offer (₹/kg)', '50');
      await fill(t, 'Deadline', future);
      await tapLabel(t, 'Publish');
      expect(calls.last.$2['deadline'], stamp);
      await tapLabel(t, 'Trips');
      await tapLabel(t, 'Offer transport');
      await fill(t, 'Capacity (kg)', '50');
      await fill(t, 'Transport quote (₹)', '100');
      await fill(t, 'From location', 'Madhapur');
      await fill(t, 'Estimated detour (km)', '5');
      await fill(t, 'Available from', future);
      await fill(t, 'Fuel price (₹/L)', '95');
      await fill(t, 'Efficiency (km/L)', '10');
      await fill(t, 'Overhead (₹)', '0');
      await tapLabel(t, 'Publish');
      expect(calls.last.$2['origin'], 'Madhapur');
      expect(calls.last.$2['availableAt'], stamp);
      expect(calls.last.$2['fuelPrice'], 95);
      expect(calls.last.$2['efficiency'], 10);
      expect(calls.last.$2['overhead'], 0);
    },
  );
  testWidgets('Match compares detour-only cost, utilization and warning', (
    t,
  ) async {
    final quote = {
      'id': 11,
      'cost': 95,
      'name': 'Truck',
      'km': 10,
      'fuelLitres': 1.2,
      'dieselKg': 3.17,
      'net': -10,
      'utilization': 60,
      'operatingCost': 105,
      'warning': 'Fee below cost',
    };
    await start(t, {
      'preview': {
        ...preview,
        'parts': [
          {...part, 'handlingShare': 7},
        ],
        'options': [
          quote,
          {...quote, 'id': -2, 'warning': ''},
        ],
      },
    }, role: 'Industry');
    await tapLabel(t, 'Demand');
    await tapLabel(t, 'Match suppliers');
    expect(find.textContaining('1.2 L'), findsOneWidget);
    expect(
      find.text('Diesel scenario: 3.17 kg CO₂ tailpipe (2.64 kg/L)'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Supplier handling deduction: ₹7'),
      findsOneWidget,
    );
    expect(find.textContaining('60%'), findsOneWidget);
    expect(find.textContaining('₹105'), findsOneWidget);
    expect(find.textContaining('₹-10'), findsOneWidget);
    expect(find.textContaining('Fee below cost'), findsOneWidget);
    await tapLabel(t, 'Accept trip');
    expect(calls.last.$2['tripId'], 11);
  });

  testWidgets('Large lists paginate and reset to page one on filtering', (
    t,
  ) async {
    await start(t, {
      'demands': [
        for (int i = 1; i <= 13; i++)
          {
            ...demand,
            'id': i,
            'owner': i,
            'name': 'Factory $i',
            'location': 'West',
          },
      ],
    }, role: 'Industry');
    await tapLabel(t, 'Demand');
    expect(find.text('1–12 of 13'), findsOneWidget);
    await t.tap(find.byTooltip('Next page').first);
    await t.pumpAndSettle();
    expect(find.textContaining('Factory 1 •'), findsOneWidget);
    await tapLabel(t, 'My posts');
    expect(find.textContaining('Factory 1 •'), findsOneWidget);
    expect(find.byTooltip('Next page'), findsNothing);
  });
  testWidgets(
    'Keyboard switches tabs and escape abandons a destructive action',
    (t) async {
      await start(t, {
        'orders': [
          {...secure, 'owner': 1},
        ],
      });
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.digit4);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      await tapLabel(t, 'Cancel order');
      expect(find.text('Keep order'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Keep order'), findsNothing);
      expect(calls.last.$1, 'snapshot');
    },
  );
  testWidgets('Narrow phone and double text scale can reach order actions', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await start(
      t,
      {
        'orders': [
          {...secure, 'owner': 1, 'status': 'Collected'},
        ],
        'host': true,
        'hubs': [hub],
      },
      width: 320,
      role: 'Aggregator',
    );
    await tapLabel(t, 'Orders');
    await tapLabel(t, 'Confirm delivery');
    expect(find.text('Delivery code'), findsOneWidget);
    await tapLabel(t, 'Back');
    await tapLabel(t, 'Demand');
    await tapLabel(t, 'Request material');
    await tapLabel(t, 'Cancel');
  });
  testWidgets('Canceled, expired and disputed orders cannot be acted on', (
    t,
  ) async {
    await start(
      t,
      {
        'orders': [
          for (final state in ['Cancelled', 'Expired', 'Disputed', 'Rejected'])
            {
              ...secure,
              'status': state,
              'owner': 1,
              'carrier': 1,
              'handoffCode': '019788',
            },
        ],
      },
      role: 'Industry',
    );
    await tapLabel(t, 'Orders');
    for (final label in [
      '019788',
      'Cancel order',
      'Open dispute',
      'Confirm pickup',
      'Confirm delivery',
      'Record recovery',
      'Report failed pickup',
    ]) {
      expect(find.textContaining(label), findsNothing);
    }
  });
  testWidgets('Carrier reports failed collection with optional reason', (
    t,
  ) async {
    await showOrder(t, {...secure, 'carrier': 1});
    await tapLabel(t, 'Report failed pickup');
    await fill(t, 'Reason (optional)', 'Gate closed');
    await tapLabel(t, 'Report failed pickup');
    expect(calls.last.$1, 'failPickup');
    expect(calls.last.$2['reason'], 'Gate closed');
  });
  testWidgets('Buyer can reject the entire delivery without entering a code', (
    t,
  ) async {
    await showOrder(t, {...secure, 'status': 'Collected', 'owner': 1});
    await tapLabel(t, 'Reject delivery');
    await tapLabel(t, 'Reject delivery');
    expect(calls.last.$1, 'reject');
    expect(calls.last.$2['orderId'], 7);
    expect(calls.last.$2.containsKey('code'), isFalse);
  });
  testWidgets('Legacy collector in shared judging keeps one-tap pickup', (
    t,
  ) async {
    await showOrder(
      t,
      {...secure, 'secureHandoff': false, 'carrier': 1},
      data: {'judging': true, 'locked': true},
    );
    await tapLabel(t, 'Confirm pickup');
    expect(calls.last.$1, 'pickup');
    expect(calls.last.$2.containsKey('code'), isFalse);
  });

  testWidgets('A stale reservation cannot expose a code or take action', (
    t,
  ) async {
    await showOrder(t, {
      ...secure,
      'carrier': 1,
      'handoffCode': '123456',
      'expiresAt': '2020-01-01T12:00:00Z',
    });
    expect(find.textContaining('123456'), findsNothing);
    expect(find.text('Confirm pickup'), findsNothing);
    expect(find.textContaining('Reservation expired'), findsOneWidget);
  });
  testWidgets('Legacy passport labels disposal separately from recovery', (
    t,
  ) async {
    await showOrder(t, {
      ...order,
      'method': 'Dispose',
      'recoveredAt': '2026-05-04T12:00:00Z',
    });
    await tapLabel(t, 'View passport');
    expect(find.text('Disposed'), findsOneWidget);
    expect(find.text('Recovered · Dispose'), findsNothing);
  });
  testWidgets('Failed order cannot be booked after the demand deadline', (
    t,
  ) async {
    await showOrder(t, {
      ...secure,
      'owner': 1,
      'status': 'Failed',
      'deadline': stamp,
    });
    await tapLabel(t, 'Reschedule pickup');
    await fill(
      t,
      'Pickup time',
      DateTime.parse(future)
          .add(const Duration(hours: 2))
          .toString()
          .substring(0, 16),
    );
    await tapLabel(t, 'Save schedule');
    expect(find.textContaining('before the deadline'), findsOneWidget);
    expect(calls.last.$1, 'snapshot');
  });
  testWidgets('Collection and matching dialogs work at large text on a phone', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await start(
      t,
      {
        'hubs': [hub],
        'supplies': [
          lot,
          {...lot, 'id': 6},
        ],
      },
      width: 320,
      role: 'Aggregator',
    );
    await t.scrollUntilVisible(
      find.text('Collection hubs'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('Supply')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tapLabel(t, 'Collection hubs');
    await tapLabel(t, 'Join hub');
    await tapLabel(t, 'Cancel');
    await tapLabel(t, 'Demand');
    await t.scrollUntilVisible(
      find.text('Match suppliers'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('Demand')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tapLabel(t, 'Match suppliers');
    await tapLabel(t, 'Close');
  });
}
