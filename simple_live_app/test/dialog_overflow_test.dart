import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  Future<void> showHome(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 360);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
  }

  testWidgets('long options remain selectable after rotating to landscape',
      (tester) async {
    await showHome(tester);
    tester.view.physicalSize = const Size(360, 800);
    final result = Utils.showOptionDialog<int>(
      List.generate(20, (index) => index),
      0,
      title: 'Options',
    );
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(SimpleDialog)).height,
        lessThanOrEqualTo(324));
    expect(find.text('19').hitTestable(), findsNothing);
    await tester.ensureVisible(find.text('19'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('19'));
    await tester.pumpAndSettle();
    expect(await result, 19);
  });

  testWidgets('long help scrolls without moving the confirmation button',
      (tester) async {
    await showHome(tester);
    Utils.showInformationHelpDialog<void>(
      content: const [SizedBox(height: 1000), Text('end')],
    );
    await tester.pumpAndSettle();

    final confirm = find.text('确定').hitTestable();
    final position = tester.getCenter(confirm);
    expect(find.byType(Scrollable), findsOneWidget);
    expect(find.text('end').hitTestable(), findsNothing);
    await tester.ensureVisible(find.text('end'));
    await tester.pumpAndSettle();
    expect(find.text('end').hitTestable(), findsOneWidget);
    expect(tester.getCenter(confirm), position);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('short dialogs keep a compact centered surface', (tester) async {
    await showHome(tester);
    Utils.showDialogSafe<void>(
      context: Get.context!,
      builder: (_) => const AlertDialog(content: Text('short')),
    );
    await tester.pumpAndSettle();
    final surface = find.byKey(GlassOverlaySurface.readabilityLayerKey);
    expect(tester.getSize(surface).height, lessThan(180));
    expect(tester.getCenter(surface), const Offset(400, 180));
    Get.back<void>();
    await tester.pumpAndSettle();
  });

  testWidgets('edit actions stay above the landscape keyboard', (tester) async {
    await showHome(tester);
    final result = Utils.showEditTextDialog('value', title: 'Edit');
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    final confirm = find.text('确定');
    expect(tester.getBottomRight(confirm).dy, lessThanOrEqualTo(200));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(await result, 'value');
  });
}
