import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reloop_flutter/brand.dart';
import 'package:reloop_flutter/main.dart';

void main() {
  testWidgets('Menu, profile and system mode preserve the current page', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 740);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final platform = t.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.light;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    final app = ReLoopApp(
      home: LoopShell(
        tabs: ['Supply', 'Impact'],
        icons: [Icons.store, Icons.eco],
        pages: [
          Text('Supply content'),
          SingleChildScrollView(child: ThemePicker(settings: true)),
        ],
      ),
    );
    Brightness current() =>
        Theme.of(t.element(find.byType(LoopShell))).brightness;
    await t.pumpWidget(app);
    await t.tap(find.text('Impact'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Theme: System Default'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<ThemeMode>),
        matching: find.text('Dark'),
      ),
    );
    await t.pumpAndSettle();
    expect(current(), Brightness.dark);
    expect(find.text('Appearance'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(app);
    expect(current(), Brightness.dark);
    await t.tap(find.text('Impact'));
    await t.pumpAndSettle();
    await t.tap(find.text('Light'));
    await t.pumpAndSettle();
    platform.platformBrightnessTestValue = Brightness.dark;
    await t.pumpAndSettle();
    expect(current(), Brightness.light);
    await t.tap(find.text('System Default'));
    await t.pumpAndSettle();
    expect(current(), Brightness.dark);
    platform.platformBrightnessTestValue = Brightness.light;
    await t.pumpAndSettle();
    expect(current(), Brightness.light);
  });
}
