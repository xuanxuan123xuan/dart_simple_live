import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/mine/update/app_update_controller.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class AppUpdatePage extends GetView<AppUpdateController> {
  const AppUpdatePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('检查更新')),
      body: Obx(
        () => ListView(
          padding: AppStyle.pagePadding(),
          children: [
            _sectionTitle('自动检测'),
            SettingsCard(
              child: SwitchListTile(
                secondary: const Icon(Remix.notification_badge_line),
                title: const Text('自动检测更新'),
                subtitle: const Text('启动后静默检查，发现新版时显示提示'),
                value: controller.autoCheckEnabled.value,
                onChanged: controller.setAutoCheckEnabled,
              ),
            ),
            _sectionTitle('更新检查', top: 24),
            SettingsCard(
              child: Padding(
                padding: AppStyle.edgeInsetsA16,
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: controller.loading.value
                            ? null
                            : controller.checkUpdates,
                        icon: controller.loading.value
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Remix.refresh_line),
                        label: Text(
                          controller.loading.value ? '检查中' : '检查更新',
                        ),
                      ),
                    ),
                    AppStyle.hGap12,
                    OutlinedButton.icon(
                      onPressed: controller.openReleasePage,
                      icon: const Icon(Remix.external_link_line),
                      label: Text(controller.selectedRelease.value == null
                          ? '应用详情'
                          : '前往下载'),
                    ),
                  ],
                ),
              ),
            ),
            _sectionTitle('版本状态', top: 24),
            SettingsCard(child: _buildStatus()),
            _buildReleaseNotes(),
            if (controller.errorMessage.value != null) ...[
              _sectionTitle('检查失败', top: 24),
              SettingsCard(
                child: ListTile(
                  leading: const Icon(Remix.error_warning_line),
                  title: const Text('无法获取版本信息'),
                  subtitle: Text(controller.errorMessage.value!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, {double top = 0}) {
    return Padding(
      padding: AppStyle.edgeInsetsA12.copyWith(top: top),
      child: Text(title, style: Get.textTheme.titleSmall),
    );
  }

  Widget _buildStatus() {
    final release = controller.selectedRelease.value;
    final checkedAt = controller.checkedAt.value;
    return Column(
      children: [
        ListTile(
          leading: Icon(
            controller.hasUpdate
                ? Icons.system_update_alt
                : Icons.check_circle_outline,
          ),
          title: Text(controller.statusText),
          subtitle: Text(
            checkedAt == null
                ? '当前版本 ${controller.currentVersion}'
                : '当前版本 ${controller.currentVersion}，${Utils.parseTime(checkedAt)} 检查',
          ),
        ),
        if (release != null) ...[
          AppStyle.divider,
          ListTile(
            leading: const Icon(Remix.price_tag_3_line),
            title: const Text('远端版本'),
            subtitle: Text('Build ${release.buildNumber}'),
            trailing: Text(release.version),
          ),
        ],
      ],
    );
  }

  Widget _buildReleaseNotes() {
    final release = controller.selectedRelease.value;
    if (release == null || release.body.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('更新日志', top: 24),
        SettingsCard(
          child: Padding(
            padding: AppStyle.edgeInsetsA16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    release.tag,
                    if (release.publishedAt != null)
                      Utils.parseTime(release.publishedAt)
                  ].join(' · '),
                  style: Get.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                SelectableText(release.body),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
