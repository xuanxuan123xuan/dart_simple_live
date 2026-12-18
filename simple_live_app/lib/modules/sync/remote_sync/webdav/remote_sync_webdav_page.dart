import 'package:flutter/material.dart';
import 'package:get/get.dart';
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
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
                          title: const Text("上传完整备份"),
                          subtitle: Text(
                            "上传所有可备份的数据\n上次上传：${controller.lastUploadTime.value}",
                          ),
                          leading: const Icon(Icons.cloud_upload_outlined),
                          trailing: const Icon(Icons.chevron_right),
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
