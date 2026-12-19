import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:reloop_flutter/brand.dart';

void main() {
  for (final width in [360.0, 1280.0]) {
    testWidgets('Switch marketplace views at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: loopTheme(),
          home: LoopShell(
            pages: List.generate(5, (i) => Center(child: Text('page $i'))),
          ),
        ),
      );
      var i = 0;
      for (final tab in ['Supply', 'Demand', 'Trips', 'Orders', 'Impact']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(find.text('page $i'), findsOneWidget);
        i++;
      }
    });
  }
}
