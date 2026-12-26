import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class RemoteSyncWebDAVPage extends GetView<RemoteSyncWebDAVController> {
  const RemoteSyncWebDAVPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const PageBar("WebDAV同步"),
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
                          title: const Text("上传完整备份"),
                          subtitle: Text(
                            "上传设置和个人数据，账号需另选\n上次上传：${controller.lastUploadTime.value}",
                          ),
                          leading: const Icon(Icons.cloud_upload_outlined),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _showUploadOptions,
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

  Future<void> _showUploadOptions() async {
    final sites = <String>{}.obs;
    final proceed = await Utils.showBottomSheet<bool>(
      title: '选择要备份的账号',
      child: Builder(
          builder: (context) => Obx(() => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('默认仅备份设置、关注、历史和屏蔽数据。'),
                  Flexible(
                      child: ListView(shrinkWrap: true, children: [
                    for (final item in WebDAVRestoreItem.values
                        .where((e) => e.siteId != null))
                      CheckboxListTile(
                          title: Text(item.label),
                          value: sites.contains(item.siteId),
                          onChanged: (value) {
                            if (value == true) {
                              sites.add(item.siteId!);
                            } else {
                              sites.remove(item.siteId);
                            }
                          }),
                  ])),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(sites.isEmpty
                          ? '不含账号，继续上传'
                          : '继续上传（含${sites.length}个账号平台）')),
                ],
              ))),
    );
    if (proceed == true && !controller.isClosed) {
      await controller.doWebDAVUpload(accountSites: sites.toSet());
    }
  }

  Future<void> _showRestoreOptions() async {
    final webDAVController = controller;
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
                      GlassSwitchTile(
                        title: const Text('覆盖本地关注和标签'),
                        subtitle: const Text('默认合并标签增删，保留本地新增关注。开启后用备份替换。'),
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
