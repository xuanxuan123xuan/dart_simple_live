import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_input_dialog.dart';
import 'package:simple_live_app/services/ohos_document_service.dart';

class DanmuShieldController extends BaseController {
  final TextEditingController textEditingController = TextEditingController();
  final TextEditingController userTextEditingController =
      TextEditingController();
  final AppSettingsController settingsController =
      Get.find<AppSettingsController>();

  final RxString selectedUserSiteId =
      AppSettingsController.kGlobalUserShieldSiteId.obs;

  List<String> get userShieldSiteIds => [
        AppSettingsController.kGlobalUserShieldSiteId,
        ...Sites.allSites.keys,
      ];

  String get currentUserSiteId => selectedUserSiteId.value;

  String get currentUserSiteLabel =>
      settingsController.resolveShieldSiteLabel(currentUserSiteId);

  List<String> get currentUserShieldValues =>
      settingsController.getUserShieldValues(siteId: currentUserSiteId);

  void setSelectedUserSite(String siteId) {
    selectedUserSiteId.value = siteId;
  }

  void add() {
    final value = textEditingController.text.trim();
    if (value.isEmpty) {
      SmartDialog.showToast("请输入关键词");
      return;
    }

    settingsController.addShieldList(value);
    textEditingController.clear();
  }

  void remove(String item) {
    settingsController.removeShieldList(item);
  }

  Future<bool> edit(String oldValue, String newValue) async {
    final value = newValue.trim();
    if (value.isEmpty) {
      SmartDialog.showToast("请输入关键词");
      return false;
    }
    final success = await settingsController.updateShieldList(oldValue, value);
    SmartDialog.showToast(success ? "已更新关键词" : "更新关键词失败");
    return success;
  }

  void addUser() {
    final value = userTextEditingController.text.trim();
    if (value.isEmpty) {
      SmartDialog.showToast("请输入用户名");
      return;
    }

    settingsController.addUserShieldList(value, siteId: currentUserSiteId);
    userTextEditingController.clear();
  }

  void removeUser(String item, {String? siteId}) {
    settingsController.removeUserShieldList(
      item,
      siteId: siteId ?? currentUserSiteId,
    );
  }

  Future<bool> editUser(
    String oldValue,
    String newValue, {
    String? siteId,
  }) async {
    final value = newValue.trim();
    if (value.isEmpty) {
      SmartDialog.showToast("请输入用户名");
      return false;
    }
    final success = await settingsController.updateUserShieldList(
      oldValue,
      value,
      siteId: siteId ?? currentUserSiteId,
    );
    SmartDialog.showToast(success ? "已更新用户名" : "更新用户名失败");
    return success;
  }

  Future<void> clearKeywords() async {
    if (settingsController.shieldList.isEmpty) {
      SmartDialog.showToast("当前没有可清空的过滤关键词");
      return;
    }
    final confirm = await Utils.showAlertDialog(
      "此操作会一次性删除全部弹幕过滤关键词，删除后无法恢复。",
      title: "确认清空关键词",
      confirm: "确认清空",
      cancel: "取消",
    );
    if (!confirm) {
      return;
    }
    await settingsController.clearKeywordShieldList();
    SmartDialog.showToast("已清空过滤关键词");
  }

  Future<void> clearUsers({bool clearAll = false}) async {
    final hasValues = clearAll
        ? settingsController.userShieldList.isNotEmpty
        : currentUserShieldValues.isNotEmpty;
    if (!hasValues) {
      SmartDialog.showToast(
        clearAll ? "当前没有可清空的屏蔽用户名" : "当前分组没有可清空的屏蔽用户名",
      );
      return;
    }
    final title = clearAll ? "确认清空全部用户名" : "确认清空当前分组";
    final content = clearAll
        ? "此操作会删除所有平台的用户屏蔽名单，删除后无法恢复。"
        : "此操作会删除$currentUserSiteLabel分组下的用户屏蔽名单，删除后无法恢复。";
    final confirm = await Utils.showAlertDialog(
      content,
      title: title,
      confirm: "确认清空",
      cancel: "取消",
    );
    if (!confirm) {
      return;
    }
    await settingsController.clearUserShieldList(
      siteId: clearAll ? null : currentUserSiteId,
    );
    SmartDialog.showToast(clearAll ? "已清空全部用户名屏蔽" : "已清空当前分组");
  }

  Future<bool> savePreset(String name, {String? originalName}) async {
    final value = name.trim();
    if (value.isEmpty) {
      SmartDialog.showToast("请输入预设名称");
      return false;
    }

    if (settingsController.shieldPresetList.any((item) => item.name == value)) {
      final confirm = await Utils.showAlertDialog(
        "已有名为“$value”的预设。覆盖后，它将使用当前的关键词和用户分组。",
        title: "确认覆盖同名预设",
        confirm: "覆盖保存",
        cancel: "取消",
      );
      if (!confirm) {
        return false;
      }
    }

    final oldValue = originalName?.trim() ?? '';
    final editing = oldValue.isNotEmpty;
    final success = await settingsController.saveShieldPreset(value);
    if (!success) {
      SmartDialog.showToast(editing ? "更新屏蔽预设失败" : "保存屏蔽预设失败");
      return false;
    }
    if (editing && oldValue != value) {
      final deleted = await settingsController.deleteShieldPreset(oldValue);
      if (!deleted) {
        SmartDialog.showToast("新预设已保存，原预设删除失败");
        return false;
      }
    }
    SmartDialog.showToast(editing ? "已更新屏蔽预设" : "已保存屏蔽预设");
    return true;
  }

  Future<void> applyPreset(String name) async {
    final success = await settingsController.applyShieldPreset(name);
    SmartDialog.showToast(success ? "已启用屏蔽预设" : "启用屏蔽预设失败");
  }

  Future<void> deletePreset(String name) async {
    final success = await settingsController.deleteShieldPreset(name);
    SmartDialog.showToast(success ? "已删除屏蔽预设" : "删除屏蔽预设失败");
  }

  Future<void> exportPresetFile() async {
    try {
      final status = await Utils.checkStorgePermission();
      if (!status) {
        SmartDialog.showToast("没有存储权限");
        return;
      }
      final fileName =
          'SimpleLiveShield_${DateTime.now().millisecondsSinceEpoch ~/ 1000}.json';
      final content = settingsController.generateShieldPresetJson();
      if (Utils.isOhos) {
        final saved = await OhosDocumentService.saveText(
          fileName: fileName,
          extension: 'json',
          content: content,
        );
        if (saved) {
          SmartDialog.showToast("已导出屏蔽预设");
        }
        return;
      }

      var dir = "";
      if (Platform.isIOS) {
        dir = (await getApplicationDocumentsDirectory()).path;
      } else {
        dir = await FilePicker.platform.getDirectoryPath() ?? "";
      }
      if (dir.isEmpty) {
        return;
      }
      final file = File("$dir/$fileName");
      await file.writeAsString(content);
      SmartDialog.showToast("已导出屏蔽预设");
    } catch (e) {
      SmartDialog.showToast("导出失败：$e");
    }
  }

  void exportPresetText() {
    final content = settingsController.generateShieldPresetJson();
    Utils.showDialogSafe<dynamic>(
      context: Get.context!,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text("导出屏蔽预设"),
        content: TextFormField(
          initialValue: content,
          readOnly: true,
          minLines: 8,
          maxLines: 12,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text("关闭"),
          ),
          TextButton(
            onPressed: () {
              Utils.copyToClipboard(content);
              Navigator.of(dialogContext).pop();
            },
            child: const Text("复制"),
          ),
        ],
      ),
    );
  }

  Future<void> importPresetFile() async {
    try {
      final status = await Utils.checkStorgePermission();
      if (!status) {
        SmartDialog.showToast("没有存储权限");
        return;
      }
      final file = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null || file.files.single.path == null) {
        return;
      }
      final content = await File(file.files.single.path!).readAsString();
      await settingsController.importShieldPresetJson(content);
      SmartDialog.showToast("导入成功，当前配置和预设已更新");
    } catch (e) {
      SmartDialog.showToast("导入失败，请检查文件内容");
    }
  }

  Future<void> importPresetText() async {
    await Utils.showDialogSafe<void>(
      context: Get.context!,
      builder: (_) => DanmuShieldInputDialog(
        title: "导入屏蔽预设",
        hintText: "粘贴导出的 JSON 内容",
        emptyMessage: "内容为空",
        failureMessage: "导入失败，请检查内容是否正确",
        submitLabel: "导入",
        multiline: true,
        onSubmit: (value) async {
          await settingsController.importShieldPresetJson(value);
          SmartDialog.showToast("导入成功，当前配置和预设已更新");
          return true;
        },
      ),
    );
  }

  @override
  void onClose() {
    textEditingController.dispose();
    userTextEditingController.dispose();
    super.onClose();
  }
}
