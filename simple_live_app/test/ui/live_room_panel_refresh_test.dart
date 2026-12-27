import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Room extends LiveRoomController {
  _Room() : super(pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: '1');

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}

class _Page extends LiveRoomPage {
  @override
  Widget buildChatList() => const Text('chat page');

  @override
  Widget buildFollowList() => const Text('follow page');

  @override
  Widget buildLiveEventFlow() => const Text('event page');
}

void main() {
  testWidgets('tab selection and live counters keep the same room pages',
      (tester) async {
    Get.testMode = true;
    addTearDown(Get.reset);
    final settings = Get.put<AppSettingsController>(_Settings());
    settings.glassMode.value = AppGlassMode.off;
    settings.liveEventFlowEnable.value = true;
    settings.liveRoomTabSort.assignAll(['chat', 'follow', 'event_flow']);
    final room = Get.put<LiveRoomController>(_Room());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Column(children: [_Page().buildMessageArea()])),
    ));
    await tester.pumpAndSettle();
    TabBarView pages() => tester.widget<TabBarView>(find.byType(TabBarView));
    final initial = pages();
    await tester.tap(find.text('关注'));
    await tester.pumpAndSettle();
    expect(find.text('follow page'), findsOneWidget);
    expect(pages(), same(initial));

    room.liveEventFlows.add(const LiveRepeatedDanmuSummary(text: 'A', count: 8));
    await tester.pumpAndSettle();
    expect(find.text('动态(1)'), findsOneWidget);
    expect(pages(), same(initial));

    settings.liveRoomTabSort.assignAll(['follow', 'chat']);
    await tester.pumpAndSettle();
    expect(find.text('follow page'), findsOneWidget);
    expect(pages().children, hasLength(2));
  });
}
