import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/sync/local_sync/device/sync_device_controller.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class SyncDevicePage extends GetView<SyncDeviceController> {
  const SyncDevicePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const PageBar("同步"),
      body: ListView(
        padding: AppStyle.edgeInsetsA12.copyWith(top: 0),
        children: [
          SettingsCard(
            child: ListTile(
              leading: buildIcon(),
              title: Text(controller.info.name),
              subtitle: Text(
                  "${controller.info.type.toUpperCase()}   ${controller.info.address}"),
            ),
          ),
          AppStyle.vGap12,
          SettingsCard(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Remix.file_transfer_line),
                  title: const Text("同步完整配置包"),
                  subtitle: const Text("同步设置、关注、历史和屏蔽数据。账号请单独选择发送。"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    controller.syncProfile();
                  },
                ),
                AppStyle.divider,
                ListTile(
                  leading: const Icon(Remix.heart_line),
                  title: const Text("同步关注列表"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    controller.syncFollowAndTag();
                  },
                ),
                AppStyle.divider,
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text("同步观看记录"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    controller.syncHistory();
                  },
                ),
                AppStyle.divider,
                ListTile(
                  leading: const Icon(Remix.shield_keyhole_line),
                  title: const Text("同步弹幕屏蔽词"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    controller.syncBlockedWord();
                  },
                ),
                AppStyle.divider,
                ListTile(
                  leading: const Icon(Remix.account_circle_line),
                  title: const Text("同步哔哩哔哩账号"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    controller.syncBiliAccount();
                  },
                ),
                AppStyle.divider,
                ListTile(
                  leading: const Icon(Icons.music_note),
                  title: const Text("同步抖音账号"),
                  subtitle: const Text("给 TV 等设备同步网页登录 Cookie"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    controller.syncDouyinAccount();
                  },
                ),
                AppStyle.divider,
                ListTile(
                  enabled: controller.info.supportsAccountType('douyu'),
                  leading: const Icon(Icons.sports_esports_outlined),
                  title: const Text("同步斗鱼账号"),
                  subtitle: Text(
                    controller.info.supportsAccountType('douyu')
                        ? "同步当前保存的斗鱼 Cookie"
                        : "接收设备尚未声明支持斗鱼账号同步",
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: controller.info.supportsAccountType('douyu')
                      ? controller.syncDouyuAccount
                      : null,
                ),
                AppStyle.divider,
                ListTile(
                  enabled: controller.info.supportsAccountType('kuaishou'),
                  leading: const Icon(Icons.person),
                  title: const Text('同步快手账号池'),
                  onTap: controller.info.supportsAccountType('kuaishou')
                      ? controller.syncKuaishouAccount
                      : null,
                ),
                AppStyle.divider,
                ListTile(
                  enabled: controller.info.supportsAccountType('huya'),
                  leading: const Icon(Icons.live_tv),
                  title: const Text('同步虎牙账号'),
                  onTap: controller.info.supportsAccountType('huya')
                      ? controller.syncHuyaAccount
                      : null,
                ),
                AppStyle.divider,
                ListTile(
                  enabled: controller.info.supportsAccountType('xiaohongshu'),
                  leading: const Icon(Icons.shopping_bag_outlined),
                  title: const Text("同步小红书账号"),
                  subtitle: Text(
                    controller.info.supportsAccountType('xiaohongshu')
                        ? "同步当前保存的小红书 Cookie"
                        : "接收设备尚未声明支持小红书账号同步",
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: controller.info.supportsAccountType('xiaohongshu')
                      ? controller.syncXiaohongshuAccount
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildIcon() {
    var icon = controller.info.type.toLowerCase();

    if (icon == "android") {
      return const Icon(Remix.android_line);
    } else if (icon == "ios") {
      return const Icon(Remix.apple_line);
    } else if (icon == "tv") {
      return const Icon(Remix.tv_2_line);
    } else if (icon == "windows") {
      return const Icon(Remix.microsoft_fill);
    } else if (icon == "macos") {
      return const Icon(Remix.mac_line);
    } else if (icon == "linux") {
      return const Icon(Remix.ubuntu_line);
    } else {
      return const Icon(Remix.device_line);
    }
  }
}
