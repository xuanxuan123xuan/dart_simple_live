import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_recording_coordinator.dart';
import 'package:simple_live_app/modules/live_room/player/live_player_layout.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/modules/recordings/recording_menu_tile.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void setDualScreenLayoutMode(LivePlayerLayoutMode mode) {
    dualScreenLayoutMode.value = mode;
  }
}

class _Room extends Fake implements LiveRoomController {
  _Room({required this.supportsDouyinDualScreenLayout});

  @override
  final bool supportsDouyinDualScreenLayout;
  @override
  bool get videoPresentationEnabled => true;
  @override
  bool get useBottomSheetPlayerMenus => false;

  int scaleUpdates = 0;
  @override
  void updateScaleMode() => scaleUpdates++;
  @override
  void update([List<Object>? ids, bool condition = true]) {}
}

void main() {
  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
  });

  tearDown(() {
    Utils.debugResetRightDialog();
    Get.reset();
  });

  testWidgets('抖音全屏菜单在画面尺寸前展示三个可直接切换的双屏选项', (tester) async {
    final room = _Room(supportsDouyinDualScreenLayout: true);
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    showPlayerSettings(room);
    await tester.pumpAndSettle();

    expect(find.text('抖音双屏布局'), findsOneWidget);
    expect(find.text('自动'), findsOneWidget);
    expect(find.text('竖屏双屏'), findsOneWidget);
    expect(tester.getTopLeft(find.text('横屏双屏')).dy,
        lessThan(tester.getTopLeft(find.text('画面尺寸')).dy));
    await tester.tap(find.text('横屏双屏'));
    await tester.pumpAndSettle();
    expect(AppSettingsController.instance.dualScreenLayoutMode.value,
        LivePlayerLayoutMode.landscapeDualScreen);
    expect(room.scaleUpdates, 1);
    expect(find.text('适应'), findsOneWidget);
  });

  testWidgets('其他直播间全屏菜单隐藏双屏选项并保留画面尺寸和播放开关', (tester) async {
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    showPlayerSettings(_Room(supportsDouyinDualScreenLayout: false));
    await tester.pumpAndSettle();

    expect(find.text('抖音双屏布局'), findsNothing);
    for (final label in [
      '画面尺寸',
      '适应',
      '拉伸',
      '铺满',
      '16:9',
      '4:3',
      '自动选择最快线路',
      '全屏自动横屏'
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('录制开关随线路能力刷新，录制前先关闭菜单', (tester) async {
    String? reason = '等待当前直播线路加载完成';
    final events = <String>[];
    final recording = LiveRoomRecordingCoordinator(
      roomId: () => '1',
      roomTitle: () => '直播间',
      platform: () => 'douyin',
      canRecord: () => reason == null,
      sourceFactory: (_, __) => throw StateError('录制方式未选定'),
      prepareRecording: (_) async {
        events.add('选择录制方式');
        return null;
      },
    );
    addTearDown(recording.close);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RecordingMenuTile(
          recording: recording,
          unavailableReason: () => reason,
          closeMenu: () => events.add('关闭菜单'),
        ),
      ),
    ));
    expect(find.text('等待当前直播线路加载完成'), findsOneWidget);
    await tester.tap(find.text('录制直播'));
    expect(events, isEmpty);

    reason = null;
    recording.capabilitiesChanged();
    await tester.pumpAndSettle();
    expect(find.text('选择录制方式并保存到本地'), findsOneWidget);
    await tester.tap(find.text('录制直播'));
    await tester.pumpAndSettle();
    expect(events, ['关闭菜单', '选择录制方式']);
  });
}
