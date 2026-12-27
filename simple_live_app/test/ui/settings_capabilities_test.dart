import 'package:floating/floating.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassContainer, GlassSpecularHighlight;
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/dynamic_color_availability.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/modules/settings/appstyle_setting_page.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_page.dart';
import 'package:simple_live_app/modules/settings/multi_room_settings_page.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_controller.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_page.dart';
import 'package:simple_live_app/modules/settings/play_settings_page.dart';
import 'package:simple_live_app/modules/settings/playback_page_settings_page.dart';
import 'package:simple_live_app/modules/settings/settings_page.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  late AppSettingsController settings;
  final posture = IphoneDuoPostureService.instance.layout;
  setUp(() {
    Get.testMode = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('simple_live/app_window'),
            (call) async => null);
    settings = Get.put<AppSettingsController>(_Settings(), permanent: true);
    Get.put(IndexedSettingsController());
  });
  tearDown(() {
    posture.value = const IphoneDuoLayoutState.unknown();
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
  });
  const supported = TargetPlatformVariant(<TargetPlatform>{
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  });

  testWidgets('设置分组始终无描边和底色，启用玻璃时只保留高光', (tester) async {
    for (final brightness in Brightness.values) {
      for (final mode in AppGlassMode.values) {
        settings.glassMode.value = mode;
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Scaffold(body: SettingsCard(child: Text('选项'))),
        ));
        await tester.pumpAndSettle();
        final showHighlight = mode != AppGlassMode.off &&
            defaultTargetPlatform != TargetPlatform.iOS;
        expect(find.byType(GlassSpecularHighlight),
            showHighlight ? findsOneWidget : findsNothing);
        expect(find.byType(GlassContainer), findsNothing);
        final group = tester.widget<Material>(find.descendant(
          of: find.byType(SettingsCard),
          matching: find.byType(Material),
        ));
        expect(group.type, MaterialType.transparency);
        expect(group.shape, isNull);
        expect(group.color, isNull);
      }
    }
  }, variant: supported);

  testWidgets('short side follows resize and only pops an unavailable page',
      (tester) async {
    await mount(tester, const SettingsPage(), size: const Size(599, 1100));
    check('多开设置', false);
    check('直播间界面', true);
    check('播放器高级参数', true);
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
    check('默认多开方式', false);
    tester.view.physicalSize = const Size(390, 1100);
    await tester.pump();
    await tester.pumpAndSettle();
    check('设置', true);
    check('多开设置', false);
    check('布局间距', false);
  }, variant: mobile);

  testWidgets(
      'Duo keeps settings on cover screen without enabling inline playback',
      (tester) async {
    posture.value = const IphoneDuoLayoutState(
      kind: IphoneDuoLayoutKind.singlePane,
      supported: true,
    );
    await mount(tester, const SettingsPage(), size: const Size(390, 1050));
    check('多开设置', false);
    for (final side in [600, 599]) {
      posture.value = IphoneDuoLayoutState.fromMap({
        'layoutKind': 'singlePane',
        'hingeStatus': 'closed',
        'largestPanelShortSide': side,
      });
      await tester.pumpAndSettle();
      check('多开设置', side >= 600);
    }
    posture.value = const IphoneDuoLayoutState(
      kind: IphoneDuoLayoutKind.singlePane,
      supported: true,
      hingeStatus: 'closed',
    );
    await tester.pumpAndSettle();
    check('多开设置', true);
    expect(
        PlatformUtils.supportsInlineMultiRoomOf(
            tester.element(find.text('多开设置'))),
        isFalse);
    await tester.tap(find.text('多开设置'));
    await tester.pumpAndSettle();
    check('布局间距', true);
    tester.view.physicalSize = const Size(810, 1050);
    await tester.pumpAndSettle();
    posture.value = const IphoneDuoLayoutState.unknown();
    tester.view.physicalSize = const Size(390, 1050);
    await tester.pumpAndSettle();
    check('布局间距', true);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final side in [399, 700]) {
    testWidgets('foldable uses largest built-in short side $side',
        (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('simple_live/app_window'),
        (call) async {
          expect(call.method, 'getFoldableShortSide');
          return side.toDouble();
        },
      );
      await mount(tester, const SettingsPage(), size: const Size(375, 1000));
      check('多开设置', side >= 600);
      if (side >= 600) {
        await tester.tap(find.text('多开设置'));
        await tester.pumpAndSettle();
        check('布局间距', true);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets(
      'Android keeps the foldable page when folding onto a cover screen',
      (tester) async {
    double? largest;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/app_window'),
      (call) async => largest,
    );
    await mount(tester, const SettingsPage(), size: const Size(740, 1200));
    await tester.tap(find.text('多开设置'));
    await tester.pumpAndSettle();
    largest = 740;
    tester.view.physicalSize = const Size(375, 1200);
    await tester.pumpAndSettle();
    check('布局间距', true);
    await tester.pageBack();
    await tester.pumpAndSettle();
    check('多开设置', true);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
      'narrow desktop retains inline settings and supported window actions',
      (tester) async {
    await mount(tester, const SettingsPage(), size: const Size(410, 1500));
    check('直播间界面与快捷键', true);
    check('桌面窗口和播放器高级参数', true);
    await tester.tap(find.text('多开设置'));
    await tester.pumpAndSettle();
    check('布局间距', true);
    check('默认多开方式', defaultTargetPlatform != TargetPlatform.linux);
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
    check('后台播放保活指南', android);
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

  const nativeGlass = 'iOS 原生液态玻璃（实验性）';
  testWidgets('主页设置不再显示或探测 iOS 原生液态玻璃', (tester) async {
    var probes = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ios_tabs'),
      (call) async {
        probes++;
        return true;
      },
    );
    await mount(tester, const IndexedSettingsPage());
    check(nativeGlass, false);
    expect(probes, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final available in [false, true]) {
    testWidgets('外观设置按设备支持情况显示原生液态玻璃，无需原生会话 $available', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('simple_live/ios_tabs'),
        (call) async {
          expect(call.method, 'isSupported');
          return available;
        },
      );
      settings.iosNativeTabs.value = true;
      await mount(tester, const AppstyleSettingPage());
      check('显示效果', true);
      check(nativeGlass, available);
      if (available) {
        final tile = find.widgetWithText(SwitchListTile, nativeGlass);
        expect(tester.widget<SwitchListTile>(tile).value, isTrue);
        settings.iosNativeTabs.value = false;
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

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
    check('视频渲染加速', windows);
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
