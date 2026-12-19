import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reloop_flutter/main.dart';

void main() {
  testWidgets('industry onboarding captures generation separately from stock', (
    t,
  ) async {
    final calls = <Map<String, dynamic>>[];
    await t.pumpWidget(
      MaterialApp(
        home: RecurringPage(
          uid: 1,
          send: (a, p) async {
            if (a == 'recurringSave') calls.add(p);
            return {'profiles': [], 'matches': [], 'partnerships': []};
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Add generated material'));
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextFormField, 'Specific material'),
      'PET flakes',
    );
    await t.enterText(
      find.widgetWithText(TextFormField, 'Quantity per cycle'),
      '12',
    );
    await t.enterText(
      find.widgetWithText(TextFormField, 'Preferred price per unit (₹)'),
      '20',
    );
    await t.enterText(
      find.widgetWithText(TextFormField, 'Quality requirements'),
      'Clean',
    );
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(calls.single['direction'], 'Generate');
    expect(calls.single['quantity'], 12);
  });
}
