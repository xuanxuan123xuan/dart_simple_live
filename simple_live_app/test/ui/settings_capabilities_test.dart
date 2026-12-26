import 'package:floating/floating.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/dynamic_color_availability.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/modules/settings/appstyle_setting_page.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/modules/settings/multi_room_settings_page.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_controller.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_page.dart';
import 'package:simple_live_app/modules/settings/play_settings_page.dart';
import 'package:simple_live_app/modules/settings/playback_page_settings_page.dart';
import 'package:simple_live_app/modules/settings/settings_page.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  late AppSettingsController settings;
  setUp(() {
    Get.testMode = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('simple_live/ohos_display'),
            (call) async => null);
    settings = Get.put<AppSettingsController>(_Settings(), permanent: true);
    Get.put(IndexedSettingsController());
  });
  tearDown(() {
    Floating().reset();
    Get.reset();
  });

  Future<void> mount(WidgetTester tester, Widget page,
      {Size size = const Size(740, 2600)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      home: page,
      getPages: [
        GetPage(
            name: RoutePath.kSettingsMultiRoom,
            page: () => const MultiRoomSettingsPage()),
      ],
    ));
    await tester.pumpAndSettle();
  }

  void check(String label, bool visible) =>
      expect(find.text(label), visible ? findsOneWidget : findsNothing,
          reason: label);

  const mobile = TargetPlatformVariant(<TargetPlatform>{
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.ohos,
  });
  const supported = TargetPlatformVariant(<TargetPlatform>{
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  });

  testWidgets('short side follows resize and only pops an unavailable page',
      (tester) async {
    await mount(tester, const SettingsPage(), size: const Size(599, 1100));
    check('多开设置', false);
    check('直播间界面', true);
    final ohos = defaultTargetPlatform == TargetPlatform.ohos;
    check('高级设置', !ohos);
    check('播放器高级参数', !ohos);
    check('定时关闭', true);
    check('桌面窗口和播放器高级参数', false);
    check('主题模式与主题颜色', true);
    final narrowDividers = find.byType(Divider).evaluate().length;
    for (final size in [
      const Size(1100, 599),
      const Size(601, 1100),
      const Size(600, 1100)
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      check('多开设置', size.shortestSide >= 600);
    }
    expect(find.byType(Divider), findsNWidgets(narrowDividers + 1));
    await tester.tap(find.text('多开设置'));
    await tester.pumpAndSettle();
    check('布局间距', true);
    check('默认收起聊天区', false);
    tester.view.physicalSize = const Size(390, 1100);
    await tester.pump();
    await tester.pumpAndSettle();
    check('设置', true);
    check('多开设置', false);
    check('布局间距', false);
  }, variant: mobile);

  final ohos = TargetPlatformVariant.only(TargetPlatform.ohos);
  for (final side in [399, 599, 600, 740]) {
    testWidgets('OHOS cover screen uses the largest short side $side',
        (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('simple_live/ohos_display'),
        (call) async {
          expect(call.method, 'getFoldableShortSide');
          return side.toDouble();
        },
      );
      await mount(tester, const SettingsPage(), size: const Size(375, 1100));
      check('多开设置', side >= 600);
      if (side < 600) return;
      expect(
          PlatformUtils.supportsInlineMultiRoomOf(
              tester.element(find.text('多开设置'))),
          isFalse);
      await tester.tap(find.text('多开设置'));
      await tester.pumpAndSettle();
      check('布局间距', true);
      check('默认收起聊天区', false);
      tester.view.physicalSize = const Size(740, 1100);
      await tester.pumpAndSettle();
      check('布局间距', true);
      tester.view.physicalSize = const Size(375, 1100);
      await tester.pumpAndSettle();
      check('布局间距', true);
      await tester.pageBack();
      await tester.pumpAndSettle();
      check('多开设置', true);
    }, variant: ohos);
  }

  testWidgets('OHOS falls back to window size if display query fails',
      (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ohos_display'),
      (call) async => throw PlatformException(code: 'unavailable'),
    );
    await mount(tester, const SettingsPage(), size: const Size(390, 1100));
    check('多开设置', false);
    tester.view.physicalSize = const Size(600, 1100);
    await tester.pumpAndSettle();
    check('多开设置', true);
  }, variant: ohos);

  testWidgets('OHOS only exposes supported playback controls', (tester) async {
    await mount(tester, const PlaySettingsPage());
    check('硬件解码', false);
    check('原画省电优化', false);
    check('播放器兼容模式', false);
    check('播放缓冲策略', false);
    check('网络波动提示', true);
    check('网络波动时自动降低清晰度', true);
    check('滑动调节音量/亮度', true);
    check('数据网络清晰度', true);
    check('长按预览时播放声音', true);
  }, variant: ohos);

  testWidgets('OHOS hides desktop shortcuts', (tester) async {
    await mount(tester, const PlaybackPageSettingsPage());
    check('直播间界面', true);
    check('桌面快捷键', false);
  }, variant: ohos);

  testWidgets(
      'narrow desktop retains inline settings and supported window actions',
      (tester) async {
    await mount(tester, const SettingsPage(), size: const Size(410, 1500));
    check('直播间界面与快捷键', true);
    check('桌面窗口和播放器高级参数', true);
    await tester.tap(find.text('多开设置'));
    await tester.pumpAndSettle();
    check('布局间距', true);
    check('默认收起聊天区', defaultTargetPlatform != TargetPlatform.linux);
    check('关闭所有多开窗口', defaultTargetPlatform != TargetPlatform.linux);
  },
      variant: const TargetPlatformVariant(<TargetPlatform>{
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }));

  testWidgets('shortcuts follow desktop support', (tester) async {
    await mount(tester, const PlaybackPageSettingsPage());
    check(
        '桌面快捷键',
        ![TargetPlatform.android, TargetPlatform.iOS]
            .contains(defaultTargetPlatform));
  }, variant: supported);

  testWidgets('playback controls match the current platform', (tester) async {
    final android = defaultTargetPlatform == TargetPlatform.android;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('floating'),
      (call) async => call.method == 'pipAvailable',
    );
    await mount(tester, const PlaySettingsPage());
    check('滑动调节音量/亮度', defaultTargetPlatform != TargetPlatform.macOS);
    check('数据网络清晰度', defaultTargetPlatform != TargetPlatform.windows);
    check('原画省电优化', defaultTargetPlatform == TargetPlatform.iOS);
    check('播放器兼容模式', android);
    check('进入小窗隐藏弹幕', android);
    check('退出时自动小窗', android);
    check(
        '长按预览时播放声音',
        defaultTargetPlatform != TargetPlatform.iOS ||
            const bool.fromEnvironment('SL_ENABLE_IOS_HOLD_PREVIEW',
                defaultValue: true));
  }, variant: supported);

  testWidgets('no pip controls when Android reports unavailable',
      (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('floating'),
      (call) async => false,
    );
    await mount(tester, const PlaySettingsPage());
    check('进入小窗隐藏弹幕', false);
    check('退出时自动小窗', false);
    check('播放器中显示SC', true);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('manual colors remain accessible with stale dynamic preference',
      (tester) async {
    final available = ValueNotifier(false);
    addTearDown(available.dispose);
    settings.isDynamic.value = true;
    await mount(
        tester,
        ValueListenableBuilder<bool>(
          valueListenable: available,
          builder: (_, value, child) =>
              DynamicColorAvailability(available: value, child: child!),
          child: const AppstyleSettingPage(),
        ));
    check('动态取色', false);
    expect(find.byIcon(Icons.check), findsWidgets);
    expect(settings.isDynamic.value, isTrue);
    available.value = true;
    await tester.pumpAndSettle();
    check('动态取色', true);
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets('filters advanced output options and preserves foreign values',
      (tester) async {
    final controller = Get.put(OtherSettingsController());
    final platform = defaultTargetPlatform;
    final android = platform == TargetPlatform.android;
    final windows = platform == TargetPlatform.windows;
    settings.customPlayerOutput.value = false;
    settings.audioOutputDriver.value = windows ? 'audiotrack' : 'wasapi';
    settings.videoHardwareDecoder.value = 'auto';
    settings.videoOutputDriver.value = 'gpu';
    await mount(tester, const OtherSettingsPage(), size: const Size(390, 1600));
    check('记住窗口大小和位置', !android && platform != TargetPlatform.iOS);
    check('mpv 性能档位', platform != TargetPlatform.iOS);
    check('音频输出驱动(--ao)', false);
    settings.customPlayerOutput.value = true;
    await tester.pumpAndSettle();
    check('视频输出驱动(--vo)', android);
    check('音频输出驱动(--ao)', true);
    check('硬件解码器(--hwdec)', true);
    check('当前平台不可用', true);
    expect(settings.audioOutputDriver.value, windows ? 'audiotrack' : 'wasapi');
    for (final entry in {
      'wasapi': TargetPlatform.windows,
      'directsound': TargetPlatform.windows,
      'pulse': TargetPlatform.linux,
      'audiotrack': TargetPlatform.android,
      'aaudio': TargetPlatform.android,
      'audiounit': TargetPlatform.iOS,
    }.entries) {
      expect(controller.audioOutputDrivers.containsKey(entry.key),
          entry.value == platform);
    }
    expect(controller.hardwareDecoder.containsKey('videotoolbox'),
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS);
    expect(controller.hardwareDecoder.containsKey('mediacodec'), android);
    expect(controller.hardwareDecoder.containsKey('d3d11va'), windows);
    expect(controller.hardwareDecoder.containsKey('vaapi'),
        platform == TargetPlatform.linux);
    if (android) {
      settings.playerCompatMode.value = true;
      await tester.pumpAndSettle();
      check('视频输出驱动(--vo)', false);
      check('硬件解码器(--hwdec)', false);
      check('音频输出驱动(--ao)', true);
    }
  }, variant: supported);

  testWidgets(
      'filtered menu has no stale choice and accepts a valid replacement',
      (tester) async {
    String? selected;
    await mount(
        tester,
        Scaffold(
            body: SettingsMenu<String>(
          title: '驱动',
          value: 'wasapi',
          valueMap: const {'pulse': 'PulseAudio'},
          onChanged: (value) => selected = value,
        )));
    await tester.tap(find.text('当前平台不可用'));
    await tester.pumpAndSettle();
    check('wasapi', false);
    await tester.tap(find.text('PulseAudio'));
    await tester.pumpAndSettle();
    expect(selected, 'pulse');
  });
}
