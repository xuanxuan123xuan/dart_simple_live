import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassContainer;
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  testWidgets('iOS 内容卡片保留主题与点击，高级模式下也不创建玻璃层', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      Get.reset();
    });
    final settings = Get.put<AppSettingsController>(_Settings());
    settings.glassMode.value = AppGlassMode.premium;
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: GlassSurface(
        role: GlassSurfaceRole.content,
        fallbackColor: const Color(0xff453162),
        onTap: () => taps++,
        child: const Center(child: Text('直播封面')),
      ),
    ));
    expect(find.byType(GlassContainer), findsNothing);
    expect(tester.widgetList<Material>(find.byType(Material)).first.color,
        const Color(0xff453162));
    await tester.tap(find.text('直播封面'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('启用原生导航保留应用按钮和列表主题', (tester) async {
    final session = ValueNotifier<String?>('ready');
    addTearDown(session.dispose);
    final base = ThemeData(
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: Colors.purple)),
      listTileTheme: const ListTileThemeData(selectedColor: Colors.green),
    );
    await tester.pumpWidget(MaterialApp(
      theme: base,
      builder: (_, child) => IosGlassTheme(session: session, child: child!),
      home: const Scaffold(),
    ));
    final themed = Theme.of(tester.element(find.byType(Scaffold)));
    expect(themed.textButtonTheme, base.textButtonTheme);
    expect(themed.iconButtonTheme, base.iconButtonTheme);
    expect(themed.listTileTheme, base.listTileTheme);
    expect(themed.chipTheme, base.chipTheme);
  });

  testWidgets('iOS 减少透明度只让覆盖层变实色，设置分组沿用页面背景', (tester) async {
    final session = ValueNotifier<String?>('ready');
    final reduce = IosNativeTabs.reduceTransparency as ValueNotifier<bool>;
    addTearDown(() {
      reduce.value = false;
      session.dispose();
    });
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => IosGlassTheme(session: session, child: child!),
      home: const SettingsCard(
        child: GlassSurface(
          fallbackColor: Color(0x55003377),
          child: Text('内容'),
        ),
      ),
    ));
    final surfaces = find.descendant(
        of: find.byType(SettingsCard), matching: find.byType(Material));
    expect(tester.widgetList<Material>(surfaces).first.type,
        MaterialType.transparency);
    expect(tester.widgetList<Material>(surfaces).last.color!.a, lessThan(1));
    reduce.value = true;
    await tester.pumpAndSettle();
    expect(tester.widgetList<Material>(surfaces).first.type,
        MaterialType.transparency);
    expect(tester.widgetList<Material>(surfaces).last.color!.a, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
      'theme follows the native session without resetting routes or input',
      (tester) async {
    final session = ValueNotifier<String?>(null);
    addTearDown(session.dispose);
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => IosGlassTheme(session: session, child: child!),
      home: const Scaffold(),
    ));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: TextField()),
    ));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, '保留输入');
    ThemeData theme() => Theme.of(tester.element(field));
    expect(theme().iosGlass, isNull);
    session.value = 'ready';
    await tester.pumpAndSettle();
    expect(theme().iosGlass, isNotNull);
    expect(theme().inputDecorationTheme.filled, isTrue);
    expect(theme().checkboxTheme.shape, isA<CircleBorder>());
    expect(find.text('保留输入'), findsOneWidget);
    session.value = null;
    await tester.pumpAndSettle();
    expect(theme().iosGlass, isNull);
    expect(find.text('保留输入'), findsOneWidget);
    expect(
        tester.state<NavigatorState>(find.byType(Navigator)), same(navigator));
  });

  testWidgets('label and fallback switch toggle once and slider confirms steps',
      (tester) async {
    final session = ValueNotifier<String?>('ready');
    addTearDown(session.dispose);
    final changes = <bool>[];
    final values = <int>[];
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      builder: (_, child) => IosGlassTheme(session: session, child: child!),
      home: Scaffold(
        body: SettingsCard(
          child: Column(children: [
            SettingsSwitch(
              title: '显示弹幕',
              subtitle: '仅直播间',
              value: false,
              leading: const Icon(Icons.chat),
              onChanged: changes.add,
            ),
            SettingsNumber(
              title: '保留数量',
              value: 12,
              step: 5,
              max: 18,
              unit: '条',
              onChanged: values.add,
            ),
          ]),
        ),
      ),
    ));
    expect(find.byIcon(Icons.chat), findsOneWidget);
    final toggle = tester.widget<IosGlassSwitch>(find.byType(IosGlassSwitch));
    expect(toggle.semanticLabel, '显示弹幕，仅直播间');
    await tester.tap(find.text('显示弹幕'));
    expect(changes, [true]);
    // The widget tests have no UIKit view. Its local fallback stays usable.
    await tester.tap(find.byType(Switch));
    expect(changes, [true, true]);
    await tester.tap(find.text('保留数量'));
    await tester.pumpAndSettle();
    final slider = tester.widget<IosGlassSlider>(find.byType(IosGlassSlider));
    expect(slider.divisions, 4);
    expect(slider.semanticValue, '12条');
    slider.onChanged!(4);
    await tester.pumpAndSettle();
    expect(find.text('18条'), findsOneWidget);
    expect(values, isEmpty);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(values, [18]);
  });
}
