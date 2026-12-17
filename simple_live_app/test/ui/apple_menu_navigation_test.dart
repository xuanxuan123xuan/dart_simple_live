import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/modules/search/search_aggregate_controller.dart';
import 'package:simple_live_app/routes/apple_menu_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';

class _ReorderedTabs extends IndexedController {
  @override
  // Avoid startup tasks that require storage and a live player.
  // ignore: must_call_super
  void onInit() {
    items.assignAll(Constant.allHomePages.values.toList().reversed);
    pages.assignAll([for (final item in items) Text(item.title)]);
  }
}

class _Room extends GetxController implements LiveRoomController {
  int historyCalls = 0;

  @override
  void openHistoryPage() => historyCalls++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AppleMenuNavigation menu;
  setUp(() => menu = AppleMenuNavigation());
  tearDown(Get.reset);

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(GetMaterialApp(
      initialRoute: RoutePath.kIndex,
      navigatorObservers: [menu],
      getPages: [
        GetPage(
          name: RoutePath.kIndex,
          binding:
              BindingsBuilder<IndexedController>.put(() => _ReorderedTabs()),
          page: () {
            final root = Get.find<IndexedController>();
            return Obx(() => root.pages[root.index.value]);
          },
        ),
        GetPage(
          name: RoutePath.kSearch,
          binding:
              BindingsBuilder.put(() => SearchAggregateController(sites: [])),
          page: () => const Text('搜索'),
        ),
        GetPage(
          name: RoutePath.kHistory,
          binding: BindingsBuilder.put(() => HistoryController()),
          page: () => const Text('观看历史'),
        ),
        GetPage(
          name: RoutePath.kLiveRoomDetail,
          page: () => const Text('直播间'),
        ),
      ],
    ));
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String command) async {
    await menu.handle(MethodCall(command));
    await tester.pumpAndSettle();
  }

  testWidgets('首页和关注使用当前底栏顺序并复用主页面', (tester) async {
    await pumpApp(tester);
    final root = Get.find<IndexedController>();
    expect(find.text('我的'), findsOneWidget);
    await select(tester, 'openFollow');
    expect(find.text('关注'), findsOneWidget);
    await select(tester, 'openSearch');
    Get.toNamed(RoutePath.kLiveRoomDetail, parameters: {'roomId': '123'});
    await tester.pumpAndSettle();
    expect(find.text('直播间'), findsOneWidget);
    await select(tester, 'openHome');
    await select(tester, 'openHome');
    expect(find.text('首页'), findsOneWidget);
    expect(Get.find<IndexedController>(), same(root));
    expect(Get.key.currentState!.canPop(), isFalse);
    await select(tester, 'openHistory');
    await select(tester, 'openFollow');
    expect(find.text('关注'), findsOneWidget);
    expect(Get.key.currentState!.canPop(), isFalse);
  });

  testWidgets('从带房间号的直播间打开历史时沿用房间内的选房逻辑', (tester) async {
    await pumpApp(tester);
    Get.toNamed(RoutePath.kLiveRoomDetail, parameters: {'roomId': '123'});
    await tester.pumpAndSettle();
    final room = _Room();
    Get.put<LiveRoomController>(room);
    await select(tester, 'openHistory');
    expect(room.historyCalls, 1);
    expect(find.text('直播间'), findsOneWidget);
  });

  for (final target in ['openSearch', 'openHistory']) {
    testWidgets('$target 重复选择或跨页返回都只保留一个实例', (tester) async {
      await pumpApp(tester);
      final search = target == 'openSearch';
      final label = search ? '搜索' : '观看历史';
      await select(tester, target);
      final page = tester.element(find.text(label));
      await select(tester, target);
      await select(tester, search ? 'openHistory' : 'openSearch');
      await select(tester, target);
      expect(tester.element(find.text(label)), same(page));
      Get.back();
      await tester.pumpAndSettle();
      expect(find.text('我的'), findsOneWidget);
    });
  }
}
