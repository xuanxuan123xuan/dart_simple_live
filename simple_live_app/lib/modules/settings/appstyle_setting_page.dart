import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/dynamic_color_availability.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/services/app_icon_service.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class AppstyleSettingPage extends GetView<AppSettingsController> {
  const AppstyleSettingPage({Key? key}) : super(key: key);

  // Every platform now ships the Modern artwork in its primary icon slot, so
  // both options in the picker would render the same mark. The picker and the
  // switching code behind it are kept intact — flip this to true to expose it.
  static const bool _showAppIconPicker = false;
  static const _themeModes = [
    IosSegment('system', '跟随系统'),
    IosSegment('light', '浅色模式'),
    IosSegment('dark', '深色模式'),
  ];

  @override
  Widget build(BuildContext context) {
    final hasDynamicColor = DynamicColorAvailability.of(context);
    final glass = Theme.of(context).iosGlass;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const PageBar("外观设置"),
      body: ListView(
        padding: AppStyle.pagePadding(),
        children: [
          Padding(
            padding: AppStyle.edgeInsetsA12.copyWith(top: 0),
            child: Text(
              "显示主题",
              style: Get.textTheme.titleSmall,
            ),
          ),
          Obx(
            () => IosSegments(
              items: _themeModes,
              selectedIndex: controller.themeMode.value,
              onSelected: controller.setTheme,
              fallback: SettingsCard(
                child: RadioGroup<int>(
                  groupValue: controller.themeMode.value,
                  onChanged: (e) => controller.setTheme(e ?? 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (index, mode) in _themeModes.indexed)
                        RadioListTile<int>(
                          title: Text(mode.label),
                          visualDensity: VisualDensity.compact,
                          value: index,
                          contentPadding: AppStyle.edgeInsetsH12,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!PlatformUtils.isDesktop) ...[
            AppStyle.vGap12,
            Padding(
              padding: AppStyle.edgeInsetsA12,
              child: Text("移动端留白", style: Get.textTheme.titleSmall),
            ),
            SettingsCard(
              child: Obx(
                () => Column(
                  children: [
                    SettingsNumber(
                      title: "顶部额外留白",
                      subtitle: "仅影响普通页面，不改变全屏播放器和系统安全区",
                      value: controller.mobileTopExtraInset.value,
                      max: 80,
                      unit: "dp",
                      onChanged: controller.setMobileTopExtraInset,
                    ),
                    AppStyle.divider,
                    SettingsNumber(
                      title: "底部额外留白",
                      subtitle: "键盘弹出时不会重复增加底部空间",
                      value: controller.mobileBottomExtraInset.value,
                      max: 80,
                      unit: "dp",
                      onChanged: controller.setMobileBottomExtraInset,
                    ),
                  ],
                ),
              ),
            ),
          ],
          AppStyle.vGap12,
          Padding(
            padding: AppStyle.edgeInsetsA12,
            child: Text(
              "液态玻璃",
              style: Get.textTheme.titleSmall,
            ),
          ),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Obx(
                  () => SettingsMenu<AppGlassMode>(
                    title: "显示效果",
                    subtitle: Theme.of(context).platform == TargetPlatform.iOS
                        ? "仅调整应用自绘的玻璃效果，不影响 iOS 原生液态玻璃。"
                        : "档位越高越清透，同时提升折射与模糊质量；部分平台仅回退渲染质量",
                    value: controller.glassMode.value,
                    valueMap: {
                      for (final mode in AppGlassMode.values) mode: mode.label,
                    },
                    onChanged: controller.setGlassMode,
                  ),
                ),
                if (defaultTargetPlatform == TargetPlatform.iOS)
                  const _NativeTabsSetting(),
              ],
            ),
          ),
          ..._buildAppIconSection(context),
          AppStyle.vGap12,
          Padding(
            padding: AppStyle.edgeInsetsA12,
            child: Text(
              "主题颜色",
              style: Get.textTheme.titleSmall,
            ),
          ),
          SettingsCard(
            child: Obx(
              () => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasDynamicColor) ...[
                    SettingsSwitch(
                      value: controller.isDynamic.value,
                      title: "动态取色",
                      onChanged: (e) {
                        controller.setIsDynamic(e);
                        Get.forceAppUpdate();
                      },
                    ),
                    if (!controller.isDynamic.value) AppStyle.divider,
                  ],
                  if (!controller.isDynamic.value || !hasDynamicColor)
                    Padding(
                      padding: AppStyle.edgeInsetsA12,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Color>[
                          const Color(0xffEF5350),
                          const Color(0xff3498db),
                          const Color(0xffF06292),
                          const Color(0xff9575CD),
                          const Color(0xff26C6DA),
                          const Color(0xff26A69A),
                          const Color(0xffFFF176),
                          const Color(0xffFF9800),
                        ]
                            .map(
                              (e) => GestureDetector(
                                onTap: () {
                                  controller.setStyleColor(e.toARGB32());
                                  Get.forceAppUpdate();
                                },
                                child: Container(
                                  width: glass == null ? 36 : 44,
                                  height: glass == null ? 36 : 44,
                                  decoration: BoxDecoration(
                                    color: e,
                                    borderRadius: glass == null
                                        ? AppStyle.radius4
                                        : AppStyle.radius24,
                                    border: Border.all(
                                      color: glass?.rim ??
                                          Colors.grey.withAlpha(50),
                                      width: 1,
                                    ),
                                  ),
                                  child: Obx(
                                    () => Center(
                                      child: Icon(
                                        Icons.check,
                                        color: controller.styleColor.value ==
                                                e.toARGB32()
                                            ? (glass != null &&
                                                    e.computeLuminance() > .45
                                                ? Colors.black
                                                : Colors.white)
                                            : Colors.transparent,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The app icon picker. Hidden while [_showAppIconPicker] is false; the
  /// runtime switching path (AppSettingsController.setAppIconVariant ->
  /// AppIconService -> the platform channels) stays wired up either way.
  List<Widget> _buildAppIconSection(BuildContext context) {
    if (!_showAppIconPicker) {
      return const [];
    }
    return [
      AppStyle.vGap12,
      Padding(
        padding: AppStyle.edgeInsetsA12,
        child: Text("应用图标", style: Get.textTheme.titleSmall),
      ),
      SettingsCard(
        child: Obx(
          () => RadioGroup<String>(
            groupValue: controller.appIconVariant.value,
            onChanged: controller.appIconChanging.value
                ? (_) {}
                : (value) async {
                    if (value == null) return;
                    final error = await controller.setAppIconVariant(value);
                    if (error == null || !context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(error)),
                    );
                  },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<String>(
                  value: AppIconVariant.classic.storageValue,
                  title: const Text("Classic"),
                  subtitle: Text(
                    AppIconService.isSupported
                        ? "蓝色播放图标"
                        : "蓝色播放图标（当前平台不支持运行时切换）",
                  ),
                  secondary: const _AppIconPreview(
                    asset: "assets/images/logo.png",
                  ),
                  contentPadding: AppStyle.edgeInsetsH12,
                ),
                AppStyle.divider,
                RadioListTile<String>(
                  value: AppIconVariant.modern.storageValue,
                  title: const Text("Modern"),
                  subtitle: Text(
                    AppIconService.isSupported
                        ? "弹幕、直播信号与花体字标"
                        : "弹幕、直播信号与花体字标（当前平台不支持运行时切换）",
                  ),
                  secondary: const _AppIconPreview(
                    asset: "assets/images/app_icon_simplelive.png",
                  ),
                  contentPadding: AppStyle.edgeInsetsH12,
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }
}

class _NativeTabsSetting extends StatefulWidget {
  const _NativeTabsSetting();

  @override
  State<_NativeTabsSetting> createState() => _NativeTabsSettingState();
}

class _NativeTabsSettingState extends State<_NativeTabsSetting> {
  late final _supported = IosNativeTabs.isSupported();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _supported,
      builder: (_, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        final settings = AppSettingsController.instance;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppStyle.divider,
            Obx(
              () => SettingsSwitch(
                title: "iOS 原生液态玻璃（实验性）",
                subtitle:
                    "仅用于顶部导航栏、底部标签栏和栏内搜索、菜单。列表、表单和播放器操作保留应用原有样式。不可用时自动使用 Flutter 导航。",
                value: settings.iosNativeTabs.value,
                onChanged: settings.setIosNativeTabs,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AppIconPreview extends StatelessWidget {
  const _AppIconPreview({required this.asset});

  final String asset;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.asset(
        asset,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
      ),
    );
  }
}

// extension ColorExt on Color {
//   static int _floatToInt8(double x) {
//     return (x * 255.0).round() & 0xff;
//   }

//   int get v =>
//       _floatToInt8(a) << 24 |
//       _floatToInt8(r) << 16 |
//       _floatToInt8(g) << 8 |
//       _floatToInt8(b) << 0;
// }
