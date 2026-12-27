import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';

import 'top_bar_host.dart';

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
}

void main() {
  tearDown(() => Get.reset());

  testWidgets(
      'compact player keeps native actions anchored and rejects hidden taps',
      (tester) async {
    final player = _Player()
      ..fullScreenState.value = true
      ..showControlsState.value = true
      ..currentQualityInfo.value = '原画'
      ..currentLineInfo.value = '线路1';
    final tabs = IndexedController()
      ..items.assignAll(Constant.allHomePages.values);
    final host = TopBarHost(tester);
    host.messenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ios_tabs'),
      (call) async => call.method == 'configure' ? [0.0, 60.0, 0.0] : true,
    );
    final key = GlobalKey();
    await tester.pumpWidget(GetMaterialApp(
      navigatorObservers: [FlutterSmartDialog.observer],
      builder: FlutterSmartDialog.init(),
      home: IosNativeTabs(
        nativeContent: true,
        enabled: true,
        controller: tabs,
        builder: (_, __) => Scaffold(
          body: SizedBox(
            width: 320,
            height: 200,
            child: Stack(children: [
              buildFullBottomBar(
                player,
                padding: const EdgeInsets.only(bottom: 8),
                volumeButtonKey: key,
              ),
            ]),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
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
}
