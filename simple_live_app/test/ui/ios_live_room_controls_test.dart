import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_rank_switcher.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_follow_filter_bar.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_tab_bar.dart';
import 'package:simple_live_core/simple_live_core.dart';

import 'top_bar_host.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {
    glassMode.value = AppGlassMode.off;
  }
}

class _Player extends LiveRoomController {
  _Player() : super(pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: '1');

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  void followUser() => followed.value = true;

  @override
  void removeFollowUser() => followed.value = false;

  Rect? shareOrigin;
  @override
  Future<void> share({Rect? sharePositionOrigin}) async {
    shareOrigin = sharePositionOrigin;
  }
}

void main() {
  late TopBarHost host;
  Map getControl() => host.state['control'] as Map;
  Iterable<String> labels() =>
      (getControl()['items'] as List).map((item) => item['label'] as String);

  Future<void> mount(WidgetTester tester, Widget child) async {
    final root = IndexedController()
      ..items.assignAll(Constant.allHomePages.values);
    host = TopBarHost(tester);
    host.messenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ios_tabs'),
      (call) async => call.method == 'configure' ? [0.0, 60.0, 0.0] : true,
    );
    await tester.pumpWidget(GetMaterialApp(
      navigatorObservers: [FlutterSmartDialog.observer],
      builder: FlutterSmartDialog.init(),
      home: IosNativeTabs(
        nativeContent: true,
        enabled: true,
        controller: root,
        builder: (_, __) => Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 320, child: child),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
  });
  tearDown(() => Get.reset());

  testWidgets(
      'room actions reflect follow state and share from the tapped button',
      (tester) async {
    final player = _Player();
    Get.put<LiveRoomController>(player);
    await mount(
      tester,
      MediaQuery(
        data: const MediaQueryData(
          padding: EdgeInsets.only(left: 22, bottom: 24),
        ),
        child: Builder(builder: const LiveRoomPage().buildBottomActions),
      ),
    );
    expect(labels(), ['关注', '刷新', '分享']);
    await host.intent('0');
    await tester.pumpAndSettle();
    expect(labels().first, '取消关注');
    expect(getControl()['items'][0]['selected'], isTrue);
    await host.intent('2', {
      'frame': [190, 2, 90, 44]
    });
    expect(player.shareOrigin, const Rect.fromLTWH(220, 10, 90, 44));
    await host.intent('0');
    await tester.pumpAndSettle();
    expect(player.followed.value, isFalse);
  });

  testWidgets(
      'room selector keeps stable keys through counter updates and swipes',
      (tester) async {
    final tabs = TabController(length: 3, vsync: tester);
    addTearDown(tabs.dispose);
    final count = ValueNotifier(1);
    addTearDown(count.dispose);
    await mount(
      tester,
      Column(children: [
        ValueListenableBuilder(
          valueListenable: count,
          builder: (_, value, __) => LiveRoomTabBar(
            controller: tabs,
            keys: const ['settings', 'super_chat', 'chat'],
            labels: ['设置', 'SC($value)', '聊天'],
            onTabSelected: tabs.animateTo,
            iconBuilder: (_, __) => Icons.chat,
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: tabs,
            children: const [Text('A'), Text('B'), Text('C')],
          ),
        ),
      ]),
    );
    final initialCalls = host.calls.length;
    tabs.offset = .2;
    await tester.pump();
    tabs.offset = 0;
    await tester.pump();
    expect(host.calls, hasLength(initialCalls));
    await host.intent('select', {'id': 'super_chat', 'index': 1});
    await tester.pumpAndSettle();
    count.value = 2;
    await tester.pumpAndSettle();
    expect(labels(), ['设置', 'SC(2)', '聊天']);
    expect(getControl()['selected'], 1);
    await tester.drag(find.byType(TabBarView), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(getControl()['selected'], 2);
  });

  testWidgets('native follow selector switches to the unconfirmed status',
      (tester) async {
    var filter = 0;
    await mount(
        tester,
        StatefulBuilder(
          builder: (_, setState) => LiveRoomFollowFilterBar(
            selectedIndex: filter,
            onSelected: (index) => setState(() => filter = index),
          ),
        ));
    expect(labels(), ['全部', '直播中', '未开播', '未确认']);
    await host.intent('select', {'id': 'status-3', 'index': 3});
    await tester.pumpAndSettle();
    expect(filter, 3);
    expect(getControl()['selected'], 3);
  });

  testWidgets('rank selector taps and swipes reach the same rank controller',
      (tester) async {
    var rank = HuyaRankType.interaction;
    await mount(
        tester,
        StatefulBuilder(
          builder: (_, setState) => LiveRankSwitcher(
            tabs: huyaRankTabs,
            selected: rank,
            onSelected: (type) => setState(() => rank = type),
            child: Text(rank.name),
          ),
        ));
    expect(labels(), ['互动', '粉丝', '超粉', '守护', '贵宾']);
    await host.intent('select', {'id': 'superFans', 'index': 2});
    await tester.pumpAndSettle();
    expect(rank, HuyaRankType.superFans);
    await tester.drag(find.byType(TabBarView), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(rank, HuyaRankType.guardian);
    expect(getControl()['selected'], 3);
  });
}
