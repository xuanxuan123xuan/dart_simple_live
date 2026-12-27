import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';

import 'top_bar_host.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Player extends LiveRoomController {
  _Player() : super(pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: '1');

  Rect? volumeAnchor;

  @override
  void showVolumeSlider(BuildContext? targetContext,
      {Rect? anchor, bool keepAlive = false}) {
    expect(keepAlive, isTrue);
    volumeAnchor = anchor;
  }

  @override
  void setDanmakuVisible(bool visible) => showDanmakuState.value = visible;

  @override
  Future<void> enterFullScreen() async => fullScreenState.value = true;
}

void main() {
  tearDown(() => Get.reset());

  Future<TopBarHost> mount(WidgetTester tester, Widget child,
      {bool enabled = true, bool failCreate = false}) async {
    final tabs = IndexedController()
      ..items.assignAll(Constant.allHomePages.values);
    final host = TopBarHost(tester)..failCreate = failCreate;
    host.messenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ios_tabs'),
      (call) async => call.method == 'configure' ? [0.0, 60.0, 0.0] : true,
    );
    await tester.pumpWidget(GetMaterialApp(
      navigatorObservers: [FlutterSmartDialog.observer],
      builder: FlutterSmartDialog.init(),
      home: IosNativeTabs(
        enabled: enabled,
        controller: tabs,
        builder: (_, __) => Scaffold(
          body: SizedBox(
            width: 320,
            height: 200,
            child: Stack(children: [child]),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(IosNativeTabs.isReady, enabled);
    expect(IosNativeTabs.contentSession.value, isNull);
    return host;
  }

  testWidgets('全屏锁定键跟随原生导航，隐藏时拒绝重复操作', (tester) async {
    final player = _Player()
      ..fullScreenState.value = true
      ..showControlsState.value = true;
    final host = await mount(tester, buildLockButton(player));
    expect(host.calls, isNotEmpty);
    expect(host.state['control']['floating'], isTrue);
    expect(host.state['control']['items'].single['label'], '锁定控件');
    await host.intent('0');
    await host.intent('0');
    await tester.pumpAndSettle();
    expect(player.lockControlsState.value, isTrue);
    expect(host.state['active'], isFalse);
    player.showLockEdgeState.value = true;
    await tester.pumpAndSettle();
    expect(host.state['control']['items'].single['label'], '解锁控件');
    await host.intent('0');
    await tester.pumpAndSettle();
    expect(player.lockControlsState.value, isFalse);
    expect(player.showControlsState.value, isTrue);
  });

  for (final enabled in [false, true]) {
    final reason = enabled ? '原生视图创建失败' : '关闭原生导航';
    testWidgets('$reason 时非全屏底栏保留 Flutter 控件', (tester) async {
      final player = _Player()..showControlsState.value = true;
      final host = await mount(
        tester,
        buildNormalBottomBar(player,
            isPortrait: true, volumeButtonKey: GlobalKey()),
        enabled: enabled,
        failCreate: enabled,
      );
      expect(host.calls, isEmpty);
      expect(find.byTooltip('全屏'), findsWidgets);
    });

    testWidgets('$reason 时全屏锁定键和底栏保留 Flutter 控件', (tester) async {
      final player = _Player()
        ..fullScreenState.value = true
        ..showControlsState.value = true;
      final host = await mount(
        tester,
        Stack(children: [
          buildLockButton(player),
          buildFullBottomBar(player,
              padding: EdgeInsets.zero, volumeButtonKey: GlobalKey()),
        ]),
        enabled: enabled,
        failCreate: enabled,
      );
      expect(host.calls, isEmpty);
      expect(find.byTooltip('刷新直播间'), findsWidgets);
      await tester.tap(find.byIcon(Icons.lock_open_outlined));
      await tester.pumpAndSettle();
      expect(player.lockControlsState.value, isTrue);
    });
  }

  for (final portrait in [false, true]) {
    testWidgets('非全屏${portrait ? '竖屏' : '横屏'}底栏跟随原生导航并保留对应操作', (tester) async {
      final player = _Player()
        ..showControlsState.value = true
        ..currentQualityInfo.value = '蓝光'
        ..currentLineInfo.value = '线路2 FLV';
      final host = await mount(
        tester,
        buildNormalBottomBar(player,
            isPortrait: portrait, volumeButtonKey: GlobalKey()),
      );
      expect(host.calls, isNotEmpty);
      final control = host.state['control'] as Map;
      expect(control['floating'], isTrue);
      expect(control['statusLeading'], isTrue);
      expect(host.state['dark'], isTrue);
      final items = control['items'] as List;
      expect(items.map((item) => item['label']), [
        '刷新直播间',
        '开启弹幕',
        '弹幕设置',
        '调节音量',
        if (!portrait) ...['蓝光', '线路2 FLV'],
        '全屏',
      ]);
      await host.intent('3', {
        'frame': [100, 2, 44, 44]
      });
      expect(player.volumeAnchor, const Rect.fromLTWH(108, 146, 44, 44));
      player.showControlsState.value = false;
      await host.intent('1');
      expect(player.showDanmakuState.value, isFalse);
      await tester.pumpAndSettle();
      expect(host.state['active'], isFalse);
      player.showControlsState.value = true;
      await tester.pumpAndSettle();
      await host.intent(items.last['id']);
      expect(player.fullScreenState.value, isTrue);
      await host.intent('1');
      expect(player.showDanmakuState.value, isFalse);
    });
  }

  testWidgets(
      'compact player keeps native actions anchored and rejects hidden taps',
      (tester) async {
    final player = _Player()
      ..fullScreenState.value = true
      ..showControlsState.value = true
      ..currentQualityInfo.value = '原画'
      ..currentLineInfo.value = '线路1';
    final host = await mount(
      tester,
      buildFullBottomBar(player,
          padding: const EdgeInsets.only(bottom: 8),
          volumeButtonKey: GlobalKey()),
    );
    expect(host.calls, isNotEmpty);
    Map control() => host.state['control'] as Map;
    expect(control()['split'], 3);
    expect(control()['floating'], isTrue);
    expect((control()['items'] as List).map((a) => a['label']),
        ['刷新直播间', '开启弹幕', '弹幕设置', '调节音量', '原画', '线路1', '退出全屏']);
    await host.intent('3', {
      'frame': [100, 2, 44, 44]
    });
    expect(player.volumeAnchor, const Rect.fromLTWH(132, 146, 44, 44));
    await host.intent('1');
    await tester.pumpAndSettle();
    expect(control()['items'][1]['selected'], isTrue);
    player.lockControlsState.value = true;
    await host.intent('1');
    expect(player.showDanmakuState.value, isTrue);
    await tester.pumpAndSettle();
    expect(host.state['active'], isFalse);
    await host.intent('1');
    expect(player.showDanmakuState.value, isTrue);
    final hiddenCalls = host.calls.length;
    for (final tick in ['00:03:01', '00:03:02', '00:03:03']) {
      player.liveDuration.value = tick;
      await tester.pumpAndSettle();
    }
    expect(host.calls.length, hiddenCalls);
    player.lockControlsState.value = false;
    await tester.pumpAndSettle();
    expect(host.state['active'], isTrue);
    expect(control()['status'], '00:03:03');
    expect(host.calls.length, hiddenCalls + 1);
  });

  testWidgets('仅开启原生导航时全屏时长靠左，点击音量打开原生浮层', (tester) async {
    Get.put<AppSettingsController>(_Settings()..playerVolume.value = 64);
    final player = LiveRoomController(
        pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: '1')
      ..fullScreenState.value = true
      ..showControlsState.value = true
      ..liveDuration.value = '00:03:03';
    final host = await mount(
      tester,
      buildFullBottomBar(player,
          padding: EdgeInsets.zero, volumeButtonKey: GlobalKey()),
    );
    final control = host.state['control'] as Map;
    expect(control['status'], '00:03:03');
    expect(control['statusLeading'], isTrue);
    final calls = <MethodCall>[];
    host.messenger.setMockMethodCallHandler(
        const MethodChannel('simple_live/native_volume'), (call) async {
      calls.add(call);
      return call.method == 'show' ? true : null;
    });
    await host.intent('3', {
      'frame': [100, 2, 44, 44]
    });
    await tester.pump();
    expect(calls.single.method, 'show');
    expect(calls.single.arguments['value'], 64);
    expect(calls.single.arguments['anchor']['x'], 132);
    expect(calls.single.arguments['keepAlive'], isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(calls.last.method, 'dismiss');
    player.hideControlsTimer?.cancel();
    player.hideMouseCursorTimer?.cancel();
  });
}
