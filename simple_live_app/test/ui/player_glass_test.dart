import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/live_listening_panel.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/immersive_volume_slider.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  late AppSettingsController settings;
  setUp(() => settings = Get.put<AppSettingsController>(_Settings()));
  tearDown(Get.reset);

  for (final fullscreen in [false, true]) {
    testWidgets('Flutter 播放控件跟随玻璃档位（全屏 $fullscreen）', (tester) async {
      final player = LiveRoomController(
          pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: '1')
        ..fullScreenState.value = fullscreen
        ..showControlsState.value = true
        ..currentQualityInfo.value = '原画'
        ..currentLineInfo.value = '线路1';
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: Stack(children: [
            if (fullscreen) ...[
              buildFullTopBar(player, padding: EdgeInsets.zero),
              buildLockButton(player),
              buildFullBottomBar(player,
                  padding: EdgeInsets.zero, volumeButtonKey: GlobalKey()),
            ] else
              buildNormalBottomBar(player,
                  isPortrait: false, volumeButtonKey: GlobalKey()),
          ]),
        ),
      ));
      if (fullscreen) {
        expect(find.byIcon(Icons.arrow_back), findsOneWidget);
        expect(find.byIcon(Icons.lock_open_outlined), findsOneWidget);
      } else {
        expect(find.byTooltip('全屏'), findsWidgets);
      }
      expect(find.text('原画'), findsOneWidget);
      expect(find.text('线路1'), findsOneWidget);
      final surfaces = find.byType(GlassSurface);
      for (final mode in AppGlassMode.values) {
        settings.glassMode.value = mode;
        await tester.pump();
        if (mode == AppGlassMode.off) {
          expect(find.byType(GlassContainer), findsNothing);
          final shape = _material(tester, surfaces.first).shape!;
          expect(
              (shape as RoundedRectangleBorder).side.style, BorderStyle.solid);
          continue;
        }
        final glass =
            tester.widgetList<GlassContainer>(find.byType(GlassContainer));
        expect(glass.length, surfaces.evaluate().length, reason: mode.name);
        final tint = AppGlassAppearancePolicy.resolve(mode).surfaceTintAlpha;
        for (final control in glass) {
          expect(control.quality, GlassQuality.minimal);
          expect(control.settings!.glassColor.a, closeTo(tint / 255, 0.001));
          expect(control.platformViewBackdrop, isFalse);
        }
      }
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await tester.pumpAndSettle();
      expect(find.byType(GlassContainer), findsNothing);
      final material = _material(tester, surfaces.first);
      expect(material.color, Colors.black);
      expect((material.shape! as RoundedRectangleBorder).side, BorderSide.none);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('原生导航已启用时听直播和音量浮层仍遵循 Flutter 玻璃设置', (tester) async {
    final tabs = IndexedController()
      ..items.assignAll(Constant.allHomePages.values);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ios_tabs'),
      (call) async => call.method == 'configure' ? [0.0, 60.0, 0.0] : true,
    );
    await tester.pumpWidget(GetMaterialApp(
      builder: (_, child) =>
          IosGlassTheme(session: IosNativeTabs.session, child: child!),
      home: IosNativeTabs(
        enabled: true,
        controller: tabs,
        builder: (_, __) => Scaffold(
          body: Column(children: [
            Expanded(
              child: LiveListeningPanel(
                avatarUrl: '',
                userName: '主播',
                title: '直播',
                isListening: true,
                isChanging: false,
                canToggleMode: true,
                isPlaying: true,
                isBuffering: false,
                isFetching: false,
                isOffline: false,
                errorMessage: null,
                volume: 0.5,
                onTogglePlayback: () {},
                onVolumeChanged: (_) {},
                onReturnToVideo: () {},
                showFullscreenExit: true,
                onExitFullscreen: () {},
              ),
            ),
            ImmersiveVolumeSlider(value: 50, onChanged: (_) {}, onMute: () {}),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(IosNativeTabs.isReady, isTrue);
    expect(IosNativeTabs.contentSession.value, isNull);
    final listening = find.byType(LiveListeningPanel);
    expect(
        find.descendant(of: listening, matching: find.byType(GlassContainer)),
        findsNWidgets(4));
    final borders = find.descendant(
      of: find.byType(ImmersiveVolumeSlider),
      matching: find.byWidgetPredicate((w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).border != null),
    );
    expect(borders, findsNothing);
    final reduce = IosNativeTabs.reduceTransparency as ValueNotifier<bool>;
    addTearDown(() => reduce.value = false);
    reduce.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(GlassContainer), findsNothing);
    final surfaces = find.byType(GlassSurface);
    expect(surfaces, findsNWidgets(4));
    for (final surface in surfaces.evaluate()) {
      final material = _material(tester, find.byWidget(surface.widget));
      expect(material.color, Colors.black);
      expect((material.shape! as RoundedRectangleBorder).side, BorderSide.none);
    }
    settings.glassMode.value = AppGlassMode.off;
    await tester.pump();
    expect(borders, findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

Material _material(WidgetTester tester, Finder surface) =>
    tester.widget<Material>(
        find.descendant(of: surface, matching: find.byType(Material)).first);
