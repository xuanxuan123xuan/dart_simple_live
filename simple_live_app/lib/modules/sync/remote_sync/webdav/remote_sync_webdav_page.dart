import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class RemoteSyncWebDAVPage extends GetView<RemoteSyncWebDAVController> {
  const RemoteSyncWebDAVPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("WebDAV同步"),
      ),
      body: ListView(
        padding: AppStyle.edgeInsetsA12,
        children: [
          SettingsCard(
            child: Obx(
              () => Column(
                children: controller.notLogin.value
                    ? [
                        ListTile(
                          title: const Text("点击登录"),
                          leading: const Icon(Icons.login),
                          subtitle: const Text("登录后可以同步您的所有数据"),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            Get.toNamed(RoutePath.kRemoteSyncWebDavConfig);
                          },
                        ),
                      ]
                    : [
                        ListTile(
                          title: const Text("已登录"),
                          leading: const Icon(Icons.cloud_circle_outlined),
                          subtitle: Text(controller.user.value),
                          trailing: const Icon(Icons.logout),
                          onTap: () {
                            controller.onLogout();
                          },
                        ),
                        AppStyle.divider,
                        ListTile(
                          title: const Text("上传到云端"),
                          subtitle: Text("上次上传：${controller.lastUploadTime}"),
                          leading: const Icon(Icons.cloud_upload_outlined),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: '上传选项',
                                icon: const Icon(Icons.settings),
                                onPressed: showUploadOptions,
                              ),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                          onTap: () {
                            controller.doWebDAVUpload();
                          },
                        ),
                        AppStyle.divider,
                        ListTile(
                          title: const Text("恢复到本地"),
                          subtitle: Text(
                            "选择要恢复的数据\n上次恢复：${controller.lastRecoverTime.value}"
                            "${controller.lastRecoverSummary.value.isEmpty ? '' : '\n${controller.lastRecoverSummary.value}'}",
                          ),
                          leading: const Icon(Icons.cloud_download_outlined),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _showRestoreOptions,
                        ),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void showUploadOptions() {
    Utils.showBottomSheet(
      title: '上传选项',
      child: ListView(
        shrinkWrap: true,
        children: [
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Remix.heart_line),
              title: const Text("上传关注列表"),
              value: controller.isSyncFollows.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncFollows(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Icons.history),
              title: const Text("上传播放历史记录"),
              value: controller.isSyncHistories.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncHistories(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Remix.shield_keyhole_line),
              title: const Text("上传屏蔽字"),
              value: controller.isSyncBlockWord.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncBlockWord(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Remix.account_circle_line),
              title: const Text("上传哔哩哔哩账号"),
              value: controller.isSyncBilibiliAccount.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncBilibiliAccount(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Icons.account_circle_outlined),
              title: const Text("上传抖音账号"),
              value: controller.isSyncDouyinAccount.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncDouyinAccount(),
            ),
          ),
          for (final (label, selected) in [
            ('上传快手账号池', controller.isSyncKuaishouAccount),
            ('上传虎牙账号', controller.isSyncHuyaAccount),
            ('上传斗鱼账号', controller.isSyncDouyuAccount),
            ('上传小红书账号', controller.isSyncXiaohongshuAccount),
          ]) ...[
            AppStyle.divider,
            Obx(
              () => CheckboxListTile(
                secondary: const Icon(Icons.account_circle_outlined),
                title: Text(label),
                value: selected.value,
                controlAffinity: ListTileControlAffinity.trailing,
                onChanged: (value) => selected.value = value ?? false,
              ),
            ),
          ],
          AppStyle.divider,
        ],
      ),
    );
  }

  Future<void> _showRestoreOptions() async {
    final webDAVController = controller;
    webDAVController.overwriteFollows.value = false;
    final selection = webDAVController.restoreItems;
    final proceed = await Utils.showBottomSheet<bool>(
      title: '选择恢复范围',
      child: Builder(
        builder: (sheetContext) => Obx(
          () => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  primary: false,
                  children: [
                    CheckboxListTile(
                      title: const Text('全选'),
                      value:
                          selection.length == WebDAVRestoreItem.values.length,
                      onChanged: (checked) {
                        if (checked == true) {
                          selection.addAll(WebDAVRestoreItem.values);
                        } else {
                          selection.clear();
                        }
                      },
                    ),
                    AppStyle.divider,
                    if (selection.contains(WebDAVRestoreItem.follows))
                      SwitchListTile(
                        title: const Text('覆盖本地关注和标签'),
                        subtitle: const Text('关闭时合并标签增删，保留本机新增的标签'),
                        value: webDAVController.overwriteFollows.value,
                        onChanged: (value) =>
                            webDAVController.overwriteFollows.value = value,
                      ),
                    for (final item in WebDAVRestoreItem.values)
                      CheckboxListTile(
                        title: Text(item.label),
                        value: selection.contains(item),
                        onChanged: (checked) {
                          if (checked == true) {
                            selection.add(item);
                          } else {
                            selection.remove(item);
                          }
                        },
                      ),
                  ],
                ),
              ),
              Padding(
                padding: AppStyle.edgeInsetsA12,
                child: FilledButton(
                  onPressed: selection.isEmpty
                      ? null
                      : () => Navigator.of(sheetContext).pop(true),
                  child: Text(
                    selection.isEmpty
                        ? '请至少选择一项'
                        : '继续恢复（${selection.length} 项）',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (proceed == true && !webDAVController.isClosed) {
      await webDAVController.doWebDAVRecovery();
    }
  }
}
