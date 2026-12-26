import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/dynamic_color_availability.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/modules/settings/multi_room_settings_visibility.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("设置")),
      body: ListView(
        padding: AppStyle.pagePadding(),
        children: [
          _sectionTitle("界面"),
          SettingsCard(
            child: Column(
              children: [
                _entry(
                  icon: Remix.moon_line,
                  title: "外观设置",
                  subtitle: DynamicColorAvailability.of(context)
                      ? "主题、动态取色与主题颜色"
                      : "主题模式与主题颜色",
                  route: RoutePath.kAppstyleSetting,
                ),
                AppStyle.divider,
                _entry(
                  icon: Remix.home_2_line,
                  title: "主页设置",
                  subtitle: "首页栏目、平台显示与顺序",
                  route: RoutePath.kSettingsIndexed,
                ),
                AppStyle.divider,
                _entry(
                  icon: Icons.tune,
                  title: PlatformUtils.isDesktop ? "直播间界面与快捷键" : "直播间界面",
                  subtitle: "直播间标签、快捷入口和页面显示项",
                  route: RoutePath.kSettingsPlaybackPage,
                ),
              ],
            ),
          ),
          _sectionTitle("观看体验", top: 24),
          SettingsCard(
            child: Column(
              children: [
                _entry(
                  icon: Remix.play_circle_line,
                  title: "播放与网络",
                  subtitle: "清晰度、播放行为与网络设置",
                  route: RoutePath.kSettingsPlay,
                ),
                MultiRoomSettingsVisibility(
                  builder: (_, visible) => visible
                      ? Column(
                          children: [
                            AppStyle.divider,
                            _entry(
                              icon: Remix.layout_grid_line,
                              title: "多开设置",
                              subtitle: "布局、声音和性能策略",
                              route: RoutePath.kSettingsMultiRoom,
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
                AppStyle.divider,
                _entry(
                  icon: Remix.text,
                  title: "弹幕设置",
                  subtitle: "显示样式、屏蔽规则与高级过滤",
                  route: RoutePath.kSettingsDanmu,
                ),
                AppStyle.divider,
                _entry(
                  icon: Remix.heart_line,
                  title: "关注设置",
                  subtitle: defaultTargetPlatform == TargetPlatform.ohos
                      ? "自动刷新、开播通知和列表显示"
                      : "自动刷新、更新线程数与每页数量",
                  route: RoutePath.kSettingsFollow,
                ),
              ],
            ),
          ),
          _sectionTitle(PlatformUtils.supportsAdvancedSettings ? "系统与高级" : "系统",
              top: 24),
          SettingsCard(
            child: Column(
              children: [
                _entry(
                  icon: Remix.timer_2_line,
                  title: "定时关闭",
                  subtitle: "设置自动关闭时间",
                  route: RoutePath.kSettingsAutoExit,
                ),
                if (PlatformUtils.supportsAdvancedSettings) ...[
                  AppStyle.divider,
                  _entry(
                    icon: Remix.settings_4_line,
                    title: "高级设置",
                    subtitle:
                        PlatformUtils.isDesktop ? "桌面窗口和播放器高级参数" : "播放器高级参数",
                    route: RoutePath.kSettingsOther,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, {double top = 0}) {
    return Padding(
      padding: AppStyle.edgeInsetsA12.copyWith(top: top),
      child: Text(title, style: Get.textTheme.titleSmall),
    );
  }

  Widget _entry({
    required IconData icon,
    required String title,
    required String subtitle,
    required String route,
  }) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Get.toNamed(route),
    );
  }
}
