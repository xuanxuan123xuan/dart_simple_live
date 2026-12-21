import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collection/collection.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/webdav_client.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/bulk_data_import_service.dart';
import 'package:simple_live_app/services/douyin_account_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';
import 'package:simple_live_app/widgets/sync_progress_dialog.dart';
import 'package:simple_live_core/simple_live_core.dart';

Archive _decodeWebDavBackupArchive(List<int> data) {
  final zipDecoder = ZipDecoder();
  return zipDecoder.decodeBytes(data);
}

enum WebDAVRestoreItem {
  settings('应用设置'),
  follows('关注列表和标签'),
  histories('播放历史'),
  shields('弹幕屏蔽规则和预设'),
  bilibili('哔哩哔哩账号', siteId: Constant.kBiliBili),
  douyin('抖音账号', siteId: Constant.kDouyin),
  kuaishou('快手账号池', siteId: Constant.kKuaishou),
  douyu('斗鱼账号', siteId: Constant.kDouyu),
  huya('虎牙账号', siteId: Constant.kHuya),
  xiaohongshu('小红书账号', siteId: Constant.kXiaohongshu);

  const WebDAVRestoreItem(this.label, {this.siteId});

  final String label;
  final String? siteId;
}

class RemoteSyncWebDAVController extends BaseController {
  static const _profileJsonName = 'SimpleLive_Profile_v4.json';
  static const _legacyProfileJsonNames = {
    'SimpleLive_Profile_v3.json',
    'SimpleLive_Profile_v2.json',
  };

  static bool archiveContainsProfile(Iterable<String> fileNames) =>
      fileNames.any(
        (name) =>
            name == _profileJsonName || _legacyProfileJsonNames.contains(name),
      );

  // ui
  var passwordVisible = true.obs;
  final overwriteFollows = false.obs;
  final restoreItems =
      WebDAVRestoreItem.values.where((item) => item.siteId == null).toSet().obs;
  bool _recovering = false;

  late DAVClient davClient;
  var user = "--".obs;
  var lastRecoverTime = "--".obs;
  var lastUploadTime = "--".obs;
  var lastRecoverSummary = "".obs;

  static const _userFollowJsonName = 'SimpleLive_follows.json';
  static const _userHistoriesJsonName = 'SimpleLive_histories.json';
  static const _userBlockedWordJsonName = 'SimpleLive_blocked_word.json';
  static const _userBilibiliAccountJsonName =
      'SimpleLive_bilibili_account.json';
  static const _userDouyinAccountJsonName = 'SimpleLive_douyin_account.json';
  static const _userSettingsJsonName = 'SimpleLive_Settings.json';
  static const _userTagsJsonName = 'SimpleLive_Tags.json';

  static const _legacyRestoreItems = {
    _userFollowJsonName: WebDAVRestoreItem.follows,
    _userTagsJsonName: WebDAVRestoreItem.follows,
    _userHistoriesJsonName: WebDAVRestoreItem.histories,
    _userBlockedWordJsonName: WebDAVRestoreItem.shields,
    _userBilibiliAccountJsonName: WebDAVRestoreItem.bilibili,
    _userDouyinAccountJsonName: WebDAVRestoreItem.douyin,
    _userSettingsJsonName: WebDAVRestoreItem.settings,
  };

  @override
  void onInit() {
    doWebDAVInit();
    super.onInit();
  }

  // webDAV 逻辑
  // 初始化webDAV
  void doWebDAVInit() {
    var uri = LocalStorageService.instance
        .getValue(LocalStorageService.kWebDAVUri, "");
    if (uri.isEmpty) {
      notLogin.value = true;
    } else {
      user.value = LocalStorageService.instance
          .getValue(LocalStorageService.kWebDAVUser, "");
      var password = LocalStorageService.instance
          .getValue(LocalStorageService.kWebDAVPassword, "");
      davClient = DAVClient(uri, user.value, password);
      // 从未同步过默认为最新数据
      lastRecoverTime.value = Utils.parseTime(
        DateTime.fromMillisecondsSinceEpoch(
          LocalStorageService.instance.getValue(
            LocalStorageService.kWebDAVLastRecoverTime,
            DateTime.now().millisecondsSinceEpoch,
          ),
        ),
      );
      lastUploadTime.value = Utils.parseTime(
        DateTime.fromMillisecondsSinceEpoch(
          LocalStorageService.instance.getValue(
            LocalStorageService.kWebDAVLastUploadTime,
            DateTime.now().millisecondsSinceEpoch,
          ),
        ),
      );
      checkIsLogin();
    }
  }

  // 检查webDAV登录状态
  Future<void> checkIsLogin() async {
    try {
      // 返回登录结果
      bool value = await davClient.pingCompleter.future;
      notLogin.value = !value;
    } catch (e) {
      Log.e("$e", StackTrace.current);
      notLogin.value = true;
    }
  }

  // WebDAV登录
  void doWebDAVLogin(
      String webDAVUri, String webDAVUser, String webDAVPassword) async {
    // 确认登录
    davClient = DAVClient(webDAVUri, webDAVUser, webDAVPassword);
    await checkIsLogin();
    if (!notLogin.value) {
      // 保存到本地
      LocalStorageService.instance
          .setValue(LocalStorageService.kWebDAVUri, webDAVUri);
      LocalStorageService.instance
          .setValue(LocalStorageService.kWebDAVUser, webDAVUser);
      user.value = webDAVUser;
      LocalStorageService.instance
          .setValue(LocalStorageService.kWebDAVPassword, webDAVPassword);
      Get.back();
      SmartDialog.showToast("登录成功！");
    } else {
      SmartDialog.showToast("WebDAV账号密码验证失败，请重新输入！");
    }
  }

  // WebDAV登出
  @override
  Future<void> onLogout() async {
    var result = await Utils.showAlertDialog("确定要登出WebDAV账号？", title: "退出登录");
    if (result) {
      // 清除本地账号数据
      LocalStorageService.instance.setValue(LocalStorageService.kWebDAVUri, "");
      LocalStorageService.instance
          .setValue(LocalStorageService.kWebDAVUser, "");
      LocalStorageService.instance
          .setValue(LocalStorageService.kWebDAVPassword, "");
      notLogin.value = true;
    }
  }

  // webDAV上传到云端
  Future<void> doWebDAVUpload({Set<String> accountSites = const {}}) async {
    final labels = WebDAVRestoreItem.values
        .where((item) => accountSites.contains(item.siteId))
        .map((item) => item.label)
        .join('、');
    final warning = labels.isEmpty ? '本次不包含账号。' : '将上传以下登录信息：$labels。';
    if (!await Utils.showAlertDialog('上传会替换云端备份。请先恢复并合并其他设备的更新。$warning是否继续？',
        title: '确认上传')) {
      return;
    }
    SyncProgressDialog.show(const SyncProgress(stage: "正在打包备份"));
    try {
      final value = await _backupData(accountSites);
      if (value.isNotEmpty) {
        SyncProgressDialog.update(const SyncProgress(stage: "正在上传到云端"));
        var result = await davClient.backup(Uint8List.fromList(value));
        if (result) {
          SmartDialog.showToast("上传成功");
          DateTime uploadTime = DateTime.now();
          lastUploadTime.value = Utils.parseTime(uploadTime);
          LocalStorageService.instance.setValue(
              LocalStorageService.kWebDAVLastUploadTime,
              uploadTime.millisecondsSinceEpoch);
        } else {
          Log.e("备份失败", StackTrace.current);
          SmartDialog.showToast("上传失败");
        }
      } else {
        SmartDialog.showToast("上传失败");
      }
    } catch (e) {
      Log.e("WebDAV 上传失败：$e", StackTrace.current);
      SmartDialog.showToast("上传失败：${exceptionToString(e)}");
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  // 备份所有数据
  Future<List<int>> _backupData(Set<String> accountSites) async {
    final archive = Archive();
    List<int> zipBytes = [];
    try {
      final profileMap = ProfileBackupService.instance.exportProfileMap(
        options: ProfileExportOptions(accounts: accountSites.isNotEmpty),
        accountSiteIds: accountSites,
      );
      final profileJson =
          const JsonEncoder.withIndent("  ").convert(profileMap);
      archive.addFile(
        ArchiveFile.string(
          _profileJsonName,
          profileJson,
        ),
      );
      _addJsonFile(
        archive,
        _userFollowJsonName,
        {'data': profileMap['followUsers'] ?? const []},
      );
      _addJsonFile(
        archive,
        _userTagsJsonName,
        {'data': profileMap['followUserTags'] ?? const []},
      );
      _addJsonFile(
        archive,
        _userHistoriesJsonName,
        {'data': profileMap['histories'] ?? const []},
      );
      _addJsonFile(
        archive,
        _userBlockedWordJsonName,
        {'data': AppSettingsController.instance.allShieldValues.toList()},
      );
      _addJsonFile(
        archive,
        _userSettingsJsonName,
        {
          'data': ProfileBackupService.instance.filterTransportSettings(
            LocalStorageService.instance.settingsBox.toMap(),
          )
        },
      );
      final zipEncoder = ZipEncoder();
      zipBytes = zipEncoder.encode(archive) ?? <int>[];
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("备份失败：$e");
    }
    return zipBytes;
  }

  void _addJsonFile(Archive archive, String name, Map<String, dynamic> data) {
    archive.addFile(
      ArchiveFile.string(
        name,
        jsonEncode(data),
      ),
    );
  }

  static ProfileImportOptions restoreProfileOptions(
      Set<WebDAVRestoreItem> selection,
      {bool overwriteFollows = false}) {
    final sites =
        selection.map((item) => item.siteId).whereType<String>().toSet();
    final shields = selection.contains(WebDAVRestoreItem.shields);
    return ProfileImportOptions(
      settings: selection.contains(WebDAVRestoreItem.settings),
      accounts: sites.isNotEmpty,
      accountSiteIds: sites,
      overwriteFollows: overwriteFollows,
      follows: selection.contains(WebDAVRestoreItem.follows),
      histories: selection.contains(WebDAVRestoreItem.histories),
      shields: shields,
      shieldPresets: shields,
    );
  }

  static bool shouldRestoreLegacyFile(
          String name, Set<WebDAVRestoreItem> selection) =>
      selection.contains(_legacyRestoreItems[name]);

  Future<void> doWebDAVRecovery() async {
    if (_recovering || restoreItems.isEmpty) return;
    final selection =
        WebDAVRestoreItem.values.where(restoreItems.contains).toSet();
    _recovering = true;
    try {
      final labels = selection.map((item) => item.label).join('、');
      final confirmed = await Utils.showAlertDialog(
        '将从云端备份恢复以下数据，所选范围内的本地数据可能被覆盖。\n\n$labels',
        title: '确认恢复到本地？',
        confirm: '确认恢复',
      );
      if (confirmed && !isClosed) {
        await _recoverFromWebDAV(selection);
      }
    } finally {
      _recovering = false;
    }
  }

  Future<void> _recoverFromWebDAV(Set<WebDAVRestoreItem> selection) async {
    SyncProgressDialog.show(const SyncProgress(stage: "正在下载备份"));
    try {
      final tempDir = await getTemporaryDirectory();
      final downloadPath = join(
        tempDir.path,
        "simple_live_webdav_backup.zip",
      );
      final downloadFile = File(downloadPath);
      if (downloadFile.existsSync()) {
        downloadFile.deleteSync();
      }
      await davClient.client.read2File(davClient.backupFile, downloadPath);
      if (!downloadFile.existsSync() || downloadFile.lengthSync() <= 0) {
        throw const FormatException("WebDAV 备份文件下载失败");
      }
      SyncProgressDialog.update(const SyncProgress(stage: "正在解压备份"));
      final data = await downloadFile.readAsBytes();
      final archive = _decodeWebDavBackupArchive(data);
      final profileFile = archive
          .where(
            (file) => file.isFile && archiveContainsProfile([file.name]),
          )
          .firstOrNull;
      if (profileFile != null) {
        try {
          final summary = await ProfileBackupService.instance.importProfileJson(
            utf8.decode(profileFile.content),
            overwrite: true,
            options: restoreProfileOptions(selection,
                overwriteFollows: overwriteFollows.value),
            onProgress: SyncProgressDialog.update,
          );
          lastRecoverSummary.value = summary.message;
          Log.i("已同步完整配置包：${summary.message}");
        } catch (e) {
          Log.e("同步完整配置包失败：${e.runtimeType}", StackTrace.current);
          rethrow;
        }
      } else {
        final results = <String>[];
        final selectedFiles = archive.where(
          (file) =>
              file.isFile && shouldRestoreLegacyFile(file.name, selection),
        );
        if (selectedFiles.isEmpty) {
          lastRecoverSummary.value = '旧版备份中没有所选数据';
          SmartDialog.showToast(lastRecoverSummary.value);
          return;
        }
        for (final file in selectedFiles) {
          final result = await _restoreLegacyFile(
            file,
            onProgress: SyncProgressDialog.update,
          );
          if (result != null && result.isNotEmpty) {
            results.add(result);
          }
        }
        lastRecoverSummary.value = results.join('；');
      }
      SmartDialog.showToast(
        lastRecoverSummary.value.isEmpty
            ? '同步完成'
            : '同步完成：${lastRecoverSummary.value}',
      );
      DateTime recoverTime = DateTime.now();
      lastRecoverTime.value = Utils.parseTime(recoverTime);
      LocalStorageService.instance.setValue(
          LocalStorageService.kWebDAVLastRecoverTime,
          recoverTime.millisecondsSinceEpoch);
    } catch (e) {
      Log.e("WebDAV 恢复失败：${e.runtimeType}", StackTrace.current);
      lastRecoverSummary.value = "恢复失败，请检查备份文件后重试";
      SmartDialog.showToast(lastRecoverSummary.value);
    } finally {
      SyncProgressDialog.dismiss();
      try {
        final tempDir = await getTemporaryDirectory();
        final downloadFile =
            File(join(tempDir.path, "simple_live_webdav_backup.zip"));
        if (downloadFile.existsSync()) {
          downloadFile.deleteSync();
        }
      } catch (_) {}
    }
  }

  Future<String?> _restoreLegacyFile(
    ArchiveFile file, {
    SyncProgressCallback? onProgress,
  }) async {
    var jsonString = utf8.decode(file.content);
    var jsonData = json.decode(jsonString)['data'];
    // 同步follows
    if (file.name == _userFollowJsonName) {
      try {
        final result =
            await ProfileBackupService.instance.importLegacyDataFileMap(
          {'followUsers': jsonData},
          overwrite: overwriteFollows.value,
          options: const ProfileImportOptions(
            settings: false,
            accounts: false,
            shields: false,
            shieldPresets: false,
            follows: true,
            histories: false,
          ),
          onProgress: onProgress,
        );
        EventBus.instance.emit(Constant.kUpdateFollow, 0);
        return '关注：${result.message}';
      } catch (e) {
        Log.e('同步关注用户列表失败: ${e.runtimeType}', StackTrace.current);
      }
    } else if (file.name == _userHistoriesJsonName) {
      try {
        final result =
            await ProfileBackupService.instance.importLegacyDataFileMap(
          {'histories': jsonData},
          onProgress: onProgress,
          options: const ProfileImportOptions(
            settings: false,
            accounts: false,
            shields: false,
            shieldPresets: false,
            follows: false,
            histories: true,
          ),
        );
        EventBus.instance.emit(Constant.kUpdateHistory, 0);
        return '历史：${result.message}';
      } catch (e) {
        Log.e('同步用户观看历史记录失败: ${e.runtimeType}', StackTrace.current);
      }
    } else if (file.name == _userBlockedWordJsonName) {
      try {
        final result = await BulkDataImportService.importShieldValues(
          jsonData,
          onProgress: onProgress,
        );
        Log.i('已同步用户屏蔽词：${result.logSummary}');
        return '屏蔽词：${result.logSummary}';
      } catch (e) {
        Log.e('同步用户屏蔽词失败:${e.runtimeType}', StackTrace.current);
      }
    } else if (file.name == _userBilibiliAccountJsonName) {
      try {
        var cookie = jsonData['cookie']?.toString() ?? "";
        if (cookie.trim().isEmpty) return null;
        BiliBiliAccountService.instance.setCookie(cookie);
        BiliBiliAccountService.instance.loadUserInfo();
        return '哔哩哔哩账号：已导入';
      } catch (e) {
        Log.e('同步哔哩哔哩账号失败：${e.runtimeType}', StackTrace.current);
      }
    } else if (file.name == _userDouyinAccountJsonName) {
      try {
        final cookie = jsonData['cookie']?.toString() ?? "";
        if (cookie.isEmpty) {
          return null;
        }
        DouyinAccountService.instance.setCookie(cookie);
        return '抖音账号：已导入';
      } catch (e) {
        Log.e('同步抖音账号失败：${e.runtimeType}', StackTrace.current);
      }
    } else if (file.name == _userSettingsJsonName) {
      try {
        final result = await ProfileBackupService.instance
            .importLegacySettingsMap(jsonData);
        return '设置：导入 ${result.settings} 项';
      } catch (e) {
        Log.e("同步用户设置失败：${e.runtimeType}", StackTrace.current);
      }
    } else if (file.name == _userTagsJsonName) {
      try {
        final result = await BulkDataImportService.importFollowTags(
          jsonData,
          overwrite: overwriteFollows.value,
          onProgress: onProgress,
        );
        EventBus.instance.emit(Constant.kUpdateFollow, 0);
        return '标签：${result.logSummary}';
      } catch (e) {
        Log.e('同步用户自定义标签失败:${e.runtimeType}', StackTrace.current);
      }
    }
    return null;
  }

  // ui控制--密码可见控制
  void changePasswordVisible() {
    passwordVisible.value = !passwordVisible.value;
  }
}
