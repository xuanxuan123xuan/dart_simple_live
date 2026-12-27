import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/danmu_shield_preset.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_input_dialog.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

part 'native_danmu_shield.dart';

class DanmuShieldPage extends GetView<DanmuShieldController> {
  const DanmuShieldPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final query = IosNativeList.preferFlutter ? controller.searchQuery : null;
    final list = ListView(
      padding: AppStyle.pagePadding(),
      children: [
        _buildSwitchSection(),
        AppStyle.vGap24,
        _buildKeywordSection(query),
        AppStyle.vGap24,
        _buildUserSection(query),
        AppStyle.vGap24,
        _buildPresetSection(query),
      ],
    );
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const PageBar("弹幕屏蔽"),
      body: query == null
          ? _NativeDanmuShield(page: this, fallback: list)
          : Column(children: [
              Padding(
                padding: AppStyle.edgeInsetsH12,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '搜索关键词、用户名或预设',
                  ),
                  onChanged: (value) => query.value = value.trim().toLowerCase(),
                ),
              ),
              Expanded(child: list),
            ]),
    );
  }

  Widget _buildSwitchSection() {
    final settings = controller.settingsController;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          "屏蔽开关",
          style: Get.textTheme.titleMedium,
        ),
        AppStyle.vGap8,
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsSwitch(
                  title: "启用弹幕屏蔽",
                  subtitle: "关闭后，关键词和用户屏蔽都会暂时失效",
                  value: settings.danmuShieldEnable.value,
                  onChanged: settings.setDanmuShieldEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "启用关键词屏蔽",
                  value: settings.danmuKeywordShieldEnable.value,
                  onChanged: settings.setDanmuKeywordShieldEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "启用用户屏蔽",
                  subtitle: "可按平台分别管理，也可在直播间点击用户名快速处理",
                  value: settings.danmuUserShieldEnable.value,
                  onChanged: settings.setDanmuUserShieldEnable,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildKeywordSection(RxString? query) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                "关键词屏蔽",
                style: Get.textTheme.titleMedium,
              ),
            ),
            Obx(
              () => FilledButton.tonalIcon(
                onPressed: controller.settingsController.shieldList.isEmpty
                    ? null
                    : controller.clearKeywords,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text("一键清空"),
              ),
            ),
          ],
        ),
        AppStyle.vGap8,
        TextField(
          controller: controller.textEditingController,
          decoration: InputDecoration(
            contentPadding: AppStyle.edgeInsetsH12,
            border: const OutlineInputBorder(),
            hintText: "请输入关键词或正则表达式",
            suffixIcon: TextButton.icon(
              onPressed: controller.add,
              icon: const Icon(Icons.add),
              label: const Text("添加"),
            ),
          ),
          onSubmitted: (_) => controller.add(),
        ),
        AppStyle.vGap4,
        Text(
          r'使用 /.../ 会按正则表达式匹配，例如 /\d+/ 可屏蔽所有数字。',
          style: Get.textTheme.bodySmall,
        ),
        AppStyle.vGap12,
        Obx(
          () => Text(
            "已添加 ${controller.settingsController.shieldList.length} 个关键词（点击编辑，点叉移除）",
            style: Get.textTheme.titleSmall,
          ),
        ),
        AppStyle.vGap12,
        Obx(
          () => _buildShieldChips(
            items: controller.settingsController.shieldList,
            query: query?.value ?? '',
            onEdit: (item) => _showEditValueDialog(
              title: "编辑关键词",
              initialValue: item,
              hintText: "请输入关键词或正则表达式",
              emptyMessage: "请输入关键词",
              failureMessage: "更新关键词失败",
              onConfirm: (value) => controller.edit(item, value),
            ),
            onRemove: controller.remove,
            emptyText: "当前还没有过滤关键词",
          ),
        ),
      ],
    );
  }

  Widget _buildUserSection(RxString? query) {
    final settings = controller.settingsController;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                "用户屏蔽",
                style: Get.textTheme.titleMedium,
              ),
            ),
            Obx(
              () => FilledButton.tonalIcon(
                onPressed: controller.currentUserShieldValues.isEmpty
                    ? null
                    : controller.clearUsers,
                icon: const Icon(Icons.delete_outline),
                label: const Text("清空当前分组"),
              ),
            ),
          ],
        ),
        AppStyle.vGap8,
        Obx(
          () => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: controller.userShieldSiteIds
                .map(
                  (siteId) => FilterChip(
                    selected: controller.selectedUserSiteId.value == siteId,
                    label: Text(settings.resolveShieldSiteLabel(siteId)),
                    onSelected: (_) => controller.setSelectedUserSite(siteId),
                  ),
                )
                .toList(),
          ),
        ),
        AppStyle.vGap8,
        TextField(
          controller: controller.userTextEditingController,
          decoration: InputDecoration(
            contentPadding: AppStyle.edgeInsetsH12,
            border: const OutlineInputBorder(),
            hintText: "请输入要屏蔽的用户名",
            suffixIcon: TextButton.icon(
              onPressed: controller.addUser,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text("添加"),
            ),
          ),
          onSubmitted: (_) => controller.addUser(),
        ),
        AppStyle.vGap4,
        Text(
          "当前分组只影响对应平台；“全平台”分组会在所有平台一起生效。",
          style: Get.textTheme.bodySmall,
        ),
        AppStyle.vGap4,
        Text(
          "直播间里点击用户名还能直接屏蔽、临时禁言、备注或复制。",
          style: Get.textTheme.bodySmall,
        ),
        AppStyle.vGap12,
        Obx(() {
          final currentCount = controller.currentUserShieldValues.length;
          final globalCount = settings
              .getUserShieldValues(
                siteId: controller.currentUserSiteId,
                includeGlobal: true,
              )
              .length;
          final isGlobal = controller.currentUserSiteId ==
              controller.userShieldSiteIds.first;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "当前分组已屏蔽 $currentCount 个用户（点击编辑，点叉移除）",
                style: Get.textTheme.titleSmall,
              ),
              if (!isGlobal) ...[
                AppStyle.vGap4,
                Text(
                  "算上“全平台”分组后，本平台实际会命中 $globalCount 个用户名。",
                  style: Get.textTheme.bodySmall?.copyWith(
                    color: Colors.grey,
                  ),
                ),
              ],
            ],
          );
        }),
        AppStyle.vGap12,
        Obx(() {
          final siteId = controller.currentUserSiteId;
          return _buildShieldChips(
            items: controller.currentUserShieldValues,
            query: query?.value ?? '',
            onEdit: (item) => _showEditValueDialog(
              title: "编辑用户名",
              initialValue: item,
              hintText: "请输入要屏蔽的用户名",
              emptyMessage: "请输入用户名",
              failureMessage: "更新用户名失败",
              onConfirm: (value) =>
                  controller.editUser(item, value, siteId: siteId),
            ),
            onRemove: (item) => controller.removeUser(item, siteId: siteId),
            emptyText: "当前分组还没有屏蔽用户名",
          );
        }),
        AppStyle.vGap8,
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => controller.clearUsers(clearAll: true),
            icon: const Icon(Icons.warning_amber_outlined),
            label: const Text("清空全部平台"),
          ),
        ),
      ],
    );
  }

  Widget _buildPresetSection(RxString? query) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                "屏蔽预设",
                style: Get.textTheme.titleMedium,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _showSavePresetDialog,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text("保存当前"),
            ),
            AppStyle.hGap8,
            FilledButton.tonalIcon(
              onPressed: () => Get.toNamed(RoutePath.kSync),
              icon: const Icon(Icons.archive_outlined),
              label: const Text("管理备份"),
            ),
          ],
        ),
        AppStyle.vGap8,
        Text(
          "屏蔽规则和预设会随配置包一起备份，可在“数据与同步”统一管理。",
          style: Get.textTheme.bodySmall,
        ),
        AppStyle.vGap4,
        Text(
          "调整关键词或用户分组后，点“编辑保存”更新预设。覆盖同名预设前会请你确认。",
          style: Get.textTheme.bodySmall,
        ),
        AppStyle.vGap12,
        Obx(() {
          final filter = query?.value ?? '';
          final presets = controller.settingsController.shieldPresetList
              .where((item) => item.name.toLowerCase().contains(filter))
              .toList();
          if (presets.isEmpty) {
            return _buildEmptyBox(filter.isEmpty ? "还没有保存过屏蔽预设" : "没有匹配的结果");
          }

          return SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < presets.length; i++) ...[
                  _buildPresetItem(presets[i]),
                  if (i != presets.length - 1) AppStyle.divider,
                ],
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPresetItem(DanmuShieldPreset preset) {
    final userTotal = preset.userGroups.values.fold<int>(
      0,
      (sum, values) => sum + values.length,
    );
    return Padding(
      padding: AppStyle.edgeInsetsA12,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preset.name,
                  style: Get.textTheme.titleSmall,
                ),
                AppStyle.vGap4,
                Text(
                  "关键词 ${preset.keywords.length} 个，用户 $userTotal 个，分组 ${preset.userGroups.length} 个",
                  style: Get.textTheme.bodySmall?.copyWith(color: Colors.grey),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => controller.applyPreset(preset.name),
            child: const Text("启用"),
          ),
          TextButton(
            onPressed: () => _showSavePresetDialog(preset.name),
            child: const Text("编辑保存"),
          ),
          TextButton(
            onPressed: () => _showDeletePresetDialog(preset.name),
            child: const Text("删除"),
          ),
        ],
      ),
    );
  }

  Widget _buildShieldChips({
    required Iterable<String> items,
    required String query,
    required ValueChanged<String> onEdit,
    required ValueChanged<String> onRemove,
    required String emptyText,
  }) {
    final values = query.isEmpty
        ? items.toList()
        : items.where((item) => item.toLowerCase().contains(query)).toList();
    if (values.isEmpty) {
      return _buildEmptyBox(query.isEmpty ? emptyText : '没有匹配的结果');
    }

    return Wrap(
      runSpacing: 12,
      spacing: 12,
      children: values
          .map(
            (item) => InkWell(
              borderRadius: AppStyle.radius24,
              onTap: () => onEdit(item),
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey),
                  borderRadius: AppStyle.radius24,
                ),
                padding: AppStyle.edgeInsetsH12.copyWith(
                  top: 4,
                  bottom: 4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        item,
                        style: Get.textTheme.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    AppStyle.hGap4,
                    GestureDetector(
                      onTap: () => onRemove(item),
                      child: const Icon(Icons.close, size: 16),
                    ),
                  ],
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  void _showEditValueDialog({
    required String title,
    required String initialValue,
    required String hintText,
    required String emptyMessage,
    required String failureMessage,
    required Future<bool> Function(String) onConfirm,
  }) {
    DanmuShieldInputDialog(
      title: title,
      initialValue: initialValue,
      hintText: hintText,
      emptyMessage: emptyMessage,
      failureMessage: failureMessage,
      onSubmit: onConfirm,
    ).show();
  }

  Widget _buildEmptyBox(String text) {
    return Container(
      padding: AppStyle.edgeInsetsA12,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.withAlpha(60)),
        borderRadius: AppStyle.radius8,
      ),
      child: Text(
        text,
        style: Get.textTheme.bodyMedium?.copyWith(color: Colors.grey),
      ),
    );
  }

  void _showSavePresetDialog([String? originalName]) {
    final editing = originalName != null;
    DanmuShieldInputDialog(
      title: editing ? "编辑屏蔽预设" : "保存屏蔽预设",
      description: editing ? "保存后，预设会使用当前的关键词和用户分组。" : null,
      initialValue: originalName ?? '',
      hintText: "输入一个预设名称",
      emptyMessage: "请输入预设名称",
      failureMessage: editing ? "更新屏蔽预设失败" : "保存屏蔽预设失败",
      onSubmit: (name) =>
          controller.savePreset(name, originalName: originalName),
    ).show();
  }

  Future<void> _showDeletePresetDialog(String name) async {
    final owner = controller;
    if (await Utils.showAlertDialog('确定要删除“$name”吗？',
            title: '删除屏蔽预设', confirm: '删除') &&
        !owner.isClosed) {
      await owner.deletePreset(name);
    }
  }
}
