import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';

void main() {
  const size = Size(800, 600);
  const vertical = IphoneDuoLayoutState(
    kind: IphoneDuoLayoutKind.verticalBook,
    supported: true,
    primaryPane: Rect.fromLTWH(0, 0, 800, 280),
    secondaryPane: Rect.fromLTWH(0, 300, 800, 300),
  );
  const horizontal = IphoneDuoLayoutState(
    kind: IphoneDuoLayoutKind.horizontalSplit,
    supported: true,
    primaryPane: Rect.fromLTWH(0, 0, 480, 600),
    secondaryPane: Rect.fromLTWH(500, 0, 300, 600),
  );
  final layout = IphoneDuoPostureService.instance.layout;
  const body = SizedBox(width: 800, height: 800, key: ValueKey('body'));

  Future<void> mount(WidgetTester tester) async {
    Get.testMode = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
      tester.view.resetViewInsets();
      Utils.debugResetRightDialog();
      layout.value = const IphoneDuoLayoutState.unknown();
      Get.reset();
    });
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
  }

  testWidgets('open side panel follows the hinge and returns to single pane',
      (tester) async {
    await mount(tester);
    Utils.showRightDialog(title: 'Panel', child: body, width: 420);
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('right-side-dialog-panel'));
    final original = tester.getRect(panel);
    expect(original, const Rect.fromLTWH(380, 0, 420, 600));

    layout.value = vertical;
    await tester.pumpAndSettle();
    expect(tester.getRect(panel), const Rect.fromLTWH(380, 300, 420, 300));

    layout.value = horizontal;
    await tester.pumpAndSettle();
    expect(tester.getRect(panel), horizontal.secondaryPane);
    expect(Utils.activeRightDialogPanelWidth(size), 300);

    layout.value =
        const IphoneDuoLayoutState(kind: IphoneDuoLayoutKind.singlePane);
    await tester.pumpAndSettle();
    expect(tester.getRect(panel), original);
    Utils.hideRightDialog();
    await tester.pumpAndSettle();
  });

  for (final modal in [false, true]) {
    testWidgets('bottom sheet stays in the interaction pane (modal=$modal)',
        (tester) async {
      await mount(tester);
      layout.value = vertical;
      if (modal) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 100);
        await tester.pump();
        Utils.showModalBottomSheetSafe<void>(
          context: Get.context!,
          isScrollControlled: true,
          builder: (_) => body,
        );
      } else {
        Utils.showBottomSheet<void>(
            title: 'Sheet', showHeader: false, child: body);
      }
      await tester.pumpAndSettle();
      final content = find.byKey(body.key!);
      expect(tester.getTopLeft(content).dy, greaterThanOrEqualTo(300));
      expect(tester.getBottomLeft(content).dy,
          lessThanOrEqualTo(modal ? 500 : 600));

      layout.value = horizontal;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(content).dx, greaterThanOrEqualTo(500));
      expect(tester.getTopRight(content).dx, lessThanOrEqualTo(800));
      Get.back<void>();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('centered dialog avoids the hinge below the top safe area',
      (tester) async {
    await mount(tester);
    tester.view.padding = const FakeViewPadding(top: 40);
    layout.value = vertical;
    Utils.showDialogSafe<void>(context: Get.context!, builder: (_) => body);
    await tester.pumpAndSettle();
    final viewport = find.byType(SingleChildScrollView);
    expect(tester.getTopLeft(viewport).dy, 40);
    expect(tester.getBottomLeft(viewport).dy, 280);

    layout.value = horizontal;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(viewport).dx, 500);
    Get.back<void>();
    await tester.pumpAndSettle();
  });
}
