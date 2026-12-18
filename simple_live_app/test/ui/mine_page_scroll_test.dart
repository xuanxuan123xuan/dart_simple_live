import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/mine/mine_page.dart';

void main() {
  testWidgets('Mine only scrolls when options exceed the available height',
      (tester) async {
    const barHeight = 72.0;
    final view = tester.view;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(1280, 800);
    addTearDown(view.resetDevicePixelRatio);
    addTearDown(view.resetPhysicalSize);

    await tester.pumpWidget(GetMaterialApp(
      theme: AppStyle.lightTheme,
      home: const Scaffold(
        extendBody: true,
        bottomNavigationBar: Center(
          heightFactor: 1,
          child: SizedBox(
            width: 600,
            height: barHeight,
            child: ColoredBox(color: Colors.white),
          ),
        ),
        body: MinePage(),
      ),
    ));
    await tester.pumpAndSettle();

    final position =
        tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final lastTile = find.widgetWithText(ListTile, '检查更新');

    // The default macOS and Linux content area should show the last option
    // above the floating navigation without scrolling.
    expect(position.maxScrollExtent, 0);
    expect(tester.getBottomLeft(lastTile).dy,
        lessThanOrEqualTo(view.physicalSize.height - barHeight));

    // Center the last row behind the floating bar on a wide window.
    // Both ends should remain visible and respond to taps.
    final rowCenter = tester.getCenter(lastTile).dy;
    view.physicalSize = Size(1280, rowCenter + barHeight / 2);
    await tester.pumpAndSettle();
    expect(lastTile.hitTestable(), findsNothing);
    expect(lastTile.hitTestable(at: const Alignment(-0.9, 0)), findsOneWidget);
    expect(lastTile.hitTestable(at: const Alignment(0.9, 0)), findsOneWidget);

    view.physicalSize = const Size(400, 1000);
    await tester.pumpAndSettle();
    final fitHeight = tester.getBottomLeft(lastTile).dy + barHeight;
    view.physicalSize = Size(400, fitHeight);
    await tester.pumpAndSettle();
    expect(position.maxScrollExtent, 0);
    expect(position.physics.shouldAcceptUserOffset(position), isFalse);

    view.physicalSize = Size(400, fitHeight - 120);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    expect(tester.getBottomLeft(lastTile).dy,
        lessThanOrEqualTo(view.physicalSize.height - barHeight));

    view.physicalSize = const Size(400, 1000);
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(position.physics.shouldAcceptUserOffset(position), isFalse);
  });
}
