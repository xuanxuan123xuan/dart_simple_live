import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/multi_room/desktop_multi_room_dialog.dart';
import 'package:simple_live_app/modules/settings/multi_room_settings_visibility.dart';
import 'package:simple_live_app/services/desktop_multi_window_service.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class MultiRoomSettingsPage extends GetView<AppSettingsController> {
  const MultiRoomSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiRoomSettingsVisibility(builder: _buildPage);
  }

  Widget _buildPage(BuildContext context, bool visible) {
    if (!visible) {
      // 分屏时只退出本页，避免误关上层弹窗或刚打开的其他页面。
      if (ModalRoute.isCurrentOf(context) == true &&
          Navigator.canPop(context)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && ModalRoute.isCurrentOf(context) == true) {
            Navigator.maybePop(context);
          }
        });
      }
      return const Scaffold(
        appBar: PageBar("多开设置"),
        body: Center(child: Text("当前窗口太小，请扩大窗口后使用多开")),
      );
    }
    final platform = defaultTargetPlatform.name.toLowerCase();
    final supportsIndependentWindows =
        DesktopMultiWindowService.supportsPlatform(platform);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const PageBar("多开设置"),
      body: ListView(
        padding: AppStyle.pagePadding(),
        children: [
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (supportsIndependentWindows) ...[
                  Obx(
                    () => SettingsAction(
                      title: "默认多开方式",
                      subtitle: "仅影响从关注页发起的多开",
                      value:
                          controller.desktopMultiRoomMode.value?.label ?? "未选择",
                      onTap: () =>
                          chooseDesktopMultiRoomMode(context, controller),
                    ),
                  ),
                  AppStyle.divider,
                  Obx(
                    () => SettingsSwitch(
                      title: "默认收起聊天区",
                      subtitle: "从关注页多开时，独立直播窗口默认只保留展开按钮",
                      value: controller.multiRoomCollapseChat.value,
                      onChanged: controller.setMultiRoomCollapseChat,
                    ),
                  ),
                  AppStyle.divider,
                ],
                Obx(
                  () => SettingsSwitch(
                    title: "显示聊天区面板",
                    subtitle: "2个直播时画面左移，右侧显示聊天区；"
                        "3个直播时用空白格显示。顶部可切换来源直播间。",
                    value: controller.multiRoomShowChatPanel.value,
                    onChanged: controller.setMultiRoomShowChatPanel,
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "低内存自动降级",
                    subtitle: "进程内存较高时，自动暂停非活跃格子弹幕"
                        "（4路及以上时额外降低画质），内存回落自动恢复",
                    value: controller.multiRoomLowMemoryDegrade.value,
                    onChanged: controller.setMultiRoomLowMemoryDegrade,
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "仅允许一路声音",
                    subtitle: "取消某格静音时自动静音其他直播间；关闭后允许多路混音",
                    value: controller.multiRoomSingleAudio.value,
                    onChanged: controller.setMultiRoomSingleAudio,
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "自动调节多开画质",
                    subtitle: "主次布局下根据缓冲、内存和设备负载优先保障主画面；普通布局不自动降级",
                    value: controller.multiRoomAdaptiveQuality.value,
                    onChanged: controller.setMultiRoomAdaptiveQuality,
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsNumber(
                    title: "布局间距",
                    subtitle: supportsIndependentWindows
                        ? "影响独立窗口铺排和同屏多开间距"
                        : "多开同屏时每格画面之间的间距",
                    value: controller.effectiveMultiRoomGap,
                    min: AppSettingsController.kMultiRoomMinGap,
                    max: AppSettingsController.kMultiRoomMaxGap,
                    unit: "px",
                    onChanged: controller.setMultiRoomGap,
                  ),
                ),
              ],
            ),
          ),
          if (supportsIndependentWindows) ...[
            AppStyle.vGap12,
            const SettingsCard(
              child: SettingsAction(
                title: "关闭所有多开窗口",
                subtitle: "关闭本次从关注页多开启动的独立直播窗口",
                leading: Icon(Icons.close),
                onTap: DesktopMultiWindowService.closeOpenedRooms,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
