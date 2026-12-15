import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/widgets/glass/site_glass_tab_bar.dart';

class _TestSettingsController extends AppSettingsController {
  @override
  // Keep the widget fixture independent from Hive-backed app startup.
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  late AppSettingsController settings;

  setUp(() {
    Get.testMode = true;
    settings = Get.put<AppSettingsController>(_TestSettingsController());
    settings.siteSort.assignAll([
      Constant.kBiliBili,
      Constant.kDouyu,
      Constant.kHuya,
      Constant.kDouyin,
      Constant.kKuaishou,
    ]);
    settings.glassMode.value = AppGlassMode.off;
  });

  tearDown(Get.reset);

  Future<void> pumpBar(
    WidgetTester tester, {
    required double width,
    required bool iconOnly,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 200));
    final tabBar = DefaultTabController(
      length: Sites.supportSites.length,
      child: Builder(
        builder: (context) => SiteGlassTabBar(
          controller: DefaultTabController.of(context),
          iconOnly: iconOnly,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: tabBar,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('indicator follows fractional swipe progress', (tester) async {
    await pumpBar(tester, width: 390, iconOnly: true);
    final tab = tester.widget<SiteGlassTabBar>(find.byType(SiteGlassTabBar));
    final marker = find.byKey(const ValueKey('site-tab-indicator'));
    final start = tester.getTopLeft(marker).dx;
    tab.controller.offset = 0.5;
    await tester.pump();
    expect(tester.getTopLeft(marker).dx, closeTo(start + 28, 0.01));
    expect(tab.controller.index, 0);
  });

  testWidgets('compact icon mode keeps equal slots and semantic names',
      (tester) async {
    await pumpBar(tester, width: 390, iconOnly: true);

    expect(
      tester.getSize(find.byKey(const ValueKey('site-tab-bar-fallback'))).width,
      280,
    );
    final slotWidths = {
      for (final site in Sites.supportSites)
        tester.getSize(find.bySemanticsLabel(site.name)).width,
    };
    expect(slotWidths, {56.0});
    for (final site in Sites.supportSites) {
      expect(find.text(site.name), findsNothing);
      expect(find.bySemanticsLabel(site.name), findsOneWidget);
    }
  });

  testWidgets('wide mode keeps platform names in the same bar', (tester) async {
    await pumpBar(tester, width: 1200, iconOnly: false);

    expect(
      tester.getSize(find.byKey(const ValueKey('site-tab-bar-fallback'))).width,
      560,
    );
    for (final site in Sites.supportSites) {
      expect(find.text(site.name), findsOneWidget);
    }
  });

  testWidgets('legacy glass modes still use the fallback bar', (tester) async {
    settings.glassMode.value = AppGlassMode.standard;
    await pumpBar(tester, width: 390, iconOnly: true);

    expect(find.byKey(const ValueKey('site-glass-tab-bar')), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('site-tab-bar-fallback'))).width,
      280,
    );
    final slotWidths = {
      for (final site in Sites.supportSites)
        tester.getSize(find.bySemanticsLabel(site.name)).width,
    };
    expect(slotWidths, hasLength(1));
    for (final site in Sites.supportSites) {
      expect(find.text(site.name), findsNothing);
      expect(find.bySemanticsLabel(site.name), findsOneWidget);
    }
  });
}
