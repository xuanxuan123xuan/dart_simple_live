import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_page.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_app/widgets/status/app_loadding_widget.dart';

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

  testWidgets('idle home grid and inactive tabs stop requesting frames',
      (tester) async {
    final indexed = Get.find<IndexedController>();
    final grid = BasePageController<int>()..list.add(1);
    indexed.pages[0] = PageGridView(
      pageController: grid,
      crossAxisCount: 1,
      itemBuilder: (_, i) => Text('room ${grid.list[i]}'),
    );
    await pumpAtWidth(tester, 1200);
    const timeout = Duration(seconds: 2);
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, timeout);
    expect(find.text('room 1'), findsOneWidget);
    expect(find.byType(AppLoaddingWidget, skipOffstage: false), findsNothing);

    // Visit a tab with an ongoing load, then return to the idle home grid.
    indexed.pages[1] = const AppLoaddingWidget();
    indexed.setIndex(1);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isTrue);
    indexed.setIndex(0);
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, timeout);
    expect(find.byType(AppLoaddingWidget, skipOffstage: false), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    indexed.setIndex(1);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isTrue);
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
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    expect(background.color, theme.scaffoldBackgroundColor);
    expect(tester.getTopLeft(find.byType(IndexedStack)).dy, 0);
  });
}
