import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_page.dart';
import 'package:simple_live_app/modules/mine/mine_page.dart';

class _TestIndexedController extends IndexedController {
  // The production hook reads Hive and schedules route work; this isolated
  // layout fixture intentionally supplies inert pages instead.
  @override
  // ignore: must_call_super
  void onInit() {
    items.assignAll(Constant.allHomePages.values);
    pages.assignAll(
      List<Widget>.generate(
        items.length,
        (index) => Center(child: Text('page-$index')),
      ),
    );
  }
}

void main() {
  setUp(() {
    Get.testMode = true;
    Get.put<IndexedController>(_TestIndexedController());
  });

  tearDown(Get.reset);

  Future<void> pumpAtWidth(WidgetTester tester, double width) async {
    await tester.binding.setSurfaceSize(Size(width, 700));
    await tester.pumpWidget(
      const GetMaterialApp(
        home: IndexedPage(glassEnabled: false),
      ),
    );
    await tester.pump();
  }

  testWidgets('uses an inset bottom navigation on compact windows',
      (tester) async {
    await pumpAtWidth(tester, 390);

    expect(
        find.byKey(const ValueKey('root-bottom-navigation')), findsOneWidget);
    expect(find.byKey(const ValueKey('root-top-navigation')), findsNothing);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('root-bottom-navigation')))
          .width,
      366,
    );
    for (final item in Constant.allHomePages.values) {
      expect(find.text(item.title), findsOneWidget);
    }
  });

  testWidgets('ticks only the visible page and preserves elements', (tester) async {
    await pumpAtWidth(tester, 390);
    final first = tester.element(find.text('page-0', skipOffstage: false));
    final second = tester.element(find.text('page-1', skipOffstage: false));
    expect(TickerMode.of(first), isTrue);
    expect(TickerMode.of(second), isFalse);
    Get.find<IndexedController>().index.value = 1;
    await tester.pump();
    expect(TickerMode.of(first), isFalse);
    expect(TickerMode.of(second), isTrue);
  });

  testWidgets('Mine scrolls only when its options exceed the available height',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = Get.find<IndexedController>();
    controller.index.value =
        controller.items.indexWhere((item) => item.index == 3);
    controller.pages[controller.index.value] = const MinePage();
    await pumpAtWidth(tester, 390);
    final list = find.byType(ListView);
    final lastTile = find.widgetWithText(ListTile, '检查更新');
    final navigation = find.byKey(const ValueKey('root-bottom-navigation'));
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final fitHeight = tester.getBottomLeft(lastTile).dy +
        tester.getBottomLeft(find.byType(Scaffold)).dy -
        tester.getTopLeft(navigation).dy;

    await tester.binding.setSurfaceSize(Size(390, fitHeight));
    await tester.pumpAndSettle();
    expect(position.maxScrollExtent, 0);
    expect(position.physics.shouldAcceptUserOffset(position), isFalse);

    await tester.binding.setSurfaceSize(Size(390, fitHeight - 120));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    expect(tester.getBottomLeft(lastTile).dy,
        lessThanOrEqualTo(tester.getTopLeft(navigation).dy));

    await tester.binding.setSurfaceSize(Size(390, fitHeight + 100));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(position.physics.shouldAcceptUserOffset(position), isFalse);

    // Align the last row with the floating bar in a wide window.
    final height = tester.getBottomLeft(find.byType(Scaffold)).dy +
        tester.getCenter(lastTile).dy -
        tester.getCenter(navigation).dy;
    await tester.binding.setSurfaceSize(Size(1280, height));
    await tester.pumpAndSettle();
    expect(lastTile.hitTestable(), findsNothing);
    expect(lastTile.hitTestable(at: const Alignment(-0.9, 0)), findsOneWidget);
    expect(lastTile.hitTestable(at: const Alignment(0.9, 0)), findsOneWidget);
  });

  testWidgets('keeps the bottom navigation centered and capped on wide windows',
      (tester) async {
    await pumpAtWidth(tester, 1200);

    expect(
      find.byKey(const ValueKey('root-bottom-navigation')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('root-top-navigation')), findsNothing);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('root-bottom-navigation')))
          .width,
      600,
    );
    final background = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('root-page-background')),
    );
    final context = tester.element(find.byType(IndexedStack));
    expect(background.color, Theme.of(context).scaffoldBackgroundColor);
    expect(tester.getTopLeft(find.byType(IndexedStack)).dy, 0);
  });
}
