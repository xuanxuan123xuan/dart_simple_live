import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/ohos_document_service.dart';

class SupportToolsController extends BaseController {
  final logFiles = <SupportLogFile>[].obs;

  @override
  void onInit() {
    unawaited(_loadFilesAfterWriterReady());
    super.onInit();
  }

  void setLogEnable(bool enabled) {
    AppSettingsController.instance.setLogEnable(enabled);
    if (enabled) {
      unawaited(_loadFilesAfterWriterReady());
    }
  }

  Future<void> _loadFilesAfterWriterReady() async {
    try {
      await loadLogFiles();
    } catch (_) {
      // Logging may be unavailable; the setting still takes effect.
    }
  }

  Future<void> loadLogFiles() async {
    await Log.flushWriter();
    final supportDir = await getApplicationSupportDirectory();
    final logDir = Directory("${supportDir.path}/log");
    if (!await logDir.exists()) await logDir.create();
    final files = <SupportLogFile>[];
    await for (final entity in logDir.list()) {
      if (entity is! File) continue;
      files.add(
        SupportLogFile(
          name: p.basename(entity.path),
          path: entity.path,
          time: await entity.lastModified(),
          size: await entity.length(),
        ),
      );
    }
    files.sort((a, b) => b.time.compareTo(a.time));
    logFiles.assignAll(files);
  }

  Future<void> cleanLog() async {
    if (AppSettingsController.instance.logEnable.value) {
      SmartDialog.showToast("请先关闭日志记录");
      return;
    }
    await Log.flushWriter();
    final supportDir = await getApplicationSupportDirectory();
    final logDir = Directory("${supportDir.path}/log");
    if (await logDir.exists()) await logDir.delete(recursive: true);
    await loadLogFiles();
  }

  Future<void> shareLogFile(
    SupportLogFile item, {
    Rect? sharePositionOrigin,
  }) async {
    await Log.flushWriter();
    if (Utils.isOhos) {
      await OhosDocumentService.shareFile(item.path, title: item.name);
      return;
    }
    final tmpDir = await getTemporaryDirectory();
    final tmpFile = await File(item.path).copy('${tmpDir.path}/${item.name}');
    await Share.shareXFiles(
      [XFile(tmpFile.path)],
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  Future<void> saveLogFile(SupportLogFile item) async {
    await Log.flushWriter();
    if (Utils.isOhos) {
      final saved = await OhosDocumentService.saveBytes(
        fileName: item.name,
        extension: 'log',
        bytes: await File(item.path).readAsBytes(),
      );
      if (saved) SmartDialog.showToast("保存成功");
      return;
    }
    final filePath = await FilePicker.platform.saveFile(
      allowedExtensions: ['log'],
      type: FileType.custom,
      fileName: item.name,
      bytes: Uint8List(0),
    );
    if (filePath == null) return;
    await File(item.path).copy(filePath);
    SmartDialog.showToast("保存成功");
  }

  Future<void> resetDefaultConfig() async {
    final confirmed = await Utils.showAlertDialog(
      "将恢复应用默认设置，清空当前弹幕屏蔽列表、用户备注、平台登录信息和 WebDAV 配置。"
      "重启后可能需要重新登录。\n\n关注列表、观看记录、屏蔽预设和日志文件会保留。确定重置吗？",
      title: "重置配置",
      confirm: "重置",
    );
    if (!confirmed) return;
    await LocalStorageService.instance.settingsBox.clear();
    await LocalStorageService.instance.shieldBox.clear();
    AppSettingsController.instance.reloadFromStorage();
    SmartDialog.showToast("重置成功，重启后完全生效");
  }
}

class SupportLogFile {
  const SupportLogFile({
    required this.name,
    required this.path,
    required this.time,
    required this.size,
  });

  final String name;
  final String path;
  final DateTime time;
  final int size;
}
