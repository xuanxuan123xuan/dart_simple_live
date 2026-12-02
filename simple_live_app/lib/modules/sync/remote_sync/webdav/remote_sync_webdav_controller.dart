import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/sync_account_type.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/webdav_client.dart';
import 'package:simple_live_app/services/bulk_data_import_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';
import 'package:simple_live_app/widgets/sync_progress_dialog.dart';
import 'package:simple_live_core/simple_live_core.dart';

Archive _decodeWebDavBackupArchive(List<int> data) {
  final zipDecoder = ZipDecoder();
  return zipDecoder.decodeBytes(data);
}

class RemoteSyncWebDAVController extends BaseController {
  // ui
  var passwordVisible = true.obs;
  // ui-用户选择是否同步
  var isSyncFollows = true.obs;
  var isSyncHistories = true.obs;
  var isSyncBlockWord = true.obs;
  var isSyncBilibiliAccount = true.obs;
  var isSyncDouyinAccount = true.obs;
  final isSyncKuaishouAccount = false.obs;
  final isSyncDouyuAccount = false.obs;
  final isSyncXiaohongshuAccount = false.obs;

  Set<String> get _selectedAccountSiteIds => {
        if (isSyncBilibiliAccount.value) SyncAccountType.bilibili,
        if (isSyncDouyinAccount.value) SyncAccountType.douyin,
        if (isSyncKuaishouAccount.value) SyncAccountType.kuaishou,
        if (isSyncDouyuAccount.value) SyncAccountType.douyu,
        if (isSyncXiaohongshuAccount.value) SyncAccountType.xiaohongshu,
      };

  late DAVClient davClient;
  var user = "--".obs;
  var lastRecoverTime = "--".obs;
  var lastUploadTime = "--".obs;

  final _userFollowJsonName = 'SimpleLive_follows.json';
  final _userHistoriesJsonName = 'SimpleLive_histories.json';
  final _userBlockedWordJsonName = 'SimpleLive_blocked_word.json';
  static const _legacyAccountFiles = {
    SyncAccountType.bilibili: 'SimpleLive_bilibili_account.json',
    SyncAccountType.douyin: 'SimpleLive_douyin_account.json',
  };
  final _userSettingsJsonName = 'SimpleLive_Settings.json';
  final _userTagsJsonName = 'SimpleLive_Tags.json';
  static const _profileJsonNames = [
    'SimpleLive_Profile_v4.json',
    'SimpleLive_Profile_v3.json',
    'SimpleLive_Profile_v2.json',
    'SimpleLive_Profile_v1.json',
  ];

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
  Future<void> doWebDAVUpload() async {
    SyncProgressDialog.show(const SyncProgress(stage: "正在打包备份"));
    try {
      final value = ZipEncoder().encode(buildBackupArchive()) ?? <int>[];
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
      Log.w("WebDAV 上传失败：${e.runtimeType}");
      SmartDialog.showToast("上传失败，请重试");
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  Archive buildBackupArchive() {
    final selected = _selectedAccountSiteIds;
    final follows = isSyncFollows.value;
    final histories = isSyncHistories.value;
    final shields = isSyncBlockWord.value;
    final profile = ProfileBackupService.instance.exportProfileMap(
      accountSiteIds: selected,
      options: ProfileExportOptions(
        accounts: selected.isNotEmpty,
        follows: follows,
        histories: histories,
        shields: shields,
        shieldPresets: shields,
      ),
    );
    final archive = Archive();
    _addJsonFile(archive, _profileJsonNames.first, profile);
    if (follows) {
      _addJsonFile(
          archive, _userFollowJsonName, {'data': profile['followUsers']});
      _addJsonFile(
          archive, _userTagsJsonName, {'data': profile['followUserTags']});
    }
    if (histories) {
      _addJsonFile(
          archive, _userHistoriesJsonName, {'data': profile['histories']});
    }
    if (shields) {
      final shield = profile['danmuShield'] as Map;
      _addJsonFile(archive, _userBlockedWordJsonName, {'data': shield['raw']});
    }
    final accounts = profile['accounts'] as Map?;
    final items = accounts?['items'] as List? ?? const [];
    for (final item in items.whereType<Map>()) {
      final name = _legacyAccountFiles[item['siteId']];
      final cookie = SyncAccountType.readCookie(item);
      if (name != null && cookie != null) {
        _addJsonFile(archive, name, {
          'data': {'cookie': cookie}
        });
      }
    }
    _addJsonFile(
      archive,
      _userSettingsJsonName,
      {'data': profile['settings']},
    );
    return archive;
  }

  void _addJsonFile(Archive archive, String name, Map<String, dynamic> data) {
    archive.addFile(
      ArchiveFile.string(
        name,
        jsonEncode(data),
      ),
    );
  }

  // webDAV恢复到本地
  void doWebDAVRecovery() async {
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
      await restoreBackupArchive(archive,
          onProgress: SyncProgressDialog.update);
      SmartDialog.showToast('同步完成');
      DateTime recoverTime = DateTime.now();
      lastRecoverTime.value = Utils.parseTime(recoverTime);
      LocalStorageService.instance.setValue(
          LocalStorageService.kWebDAVLastRecoverTime,
          recoverTime.millisecondsSinceEpoch);
    } catch (e) {
      Log.w("WebDAV 恢复失败：${e.runtimeType}");
      SmartDialog.showToast("恢复失败，备份无效或无法读取");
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

  Future<void> restoreBackupArchive(
    Archive archive, {
    SyncProgressCallback? onProgress,
  }) async {
    final selected = _selectedAccountSiteIds;
    final follows = isSyncFollows.value;
    final histories = isSyncHistories.value;
    final shields = isSyncBlockWord.value;
    final files = <String, ArchiveFile>{};
    for (final file in archive) {
      if (file.isFile) files.putIfAbsent(file.name, () => file);
    }
    ArchiveFile? profile;
    for (final name in _profileJsonNames) {
      profile = files[name];
      if (profile != null) break;
    }

    final backup = ProfileBackupService.instance;
    if (profile != null) {
      final inspection = backup.inspectProfileJson(utf8.decode(profile.content));
      final summary = await backup.importInspectedProfile(
        inspection,
        overwrite: true,
        options: ProfileImportOptions(
          accounts: selected.isNotEmpty,
          verifyBilibili: true,
          accountSiteIds: selected,
          follows: follows,
          histories: histories,
          shields: shields,
          shieldPresets: shields,
        ),
        onProgress: onProgress,
      );
      final included = inspection.payload['included'];
      if (included is Map && included['accounts'] == false) {
        selected.clear();
      } else {
        selected.removeAll(summary.importedAccountSiteIds);
      }
      Log.i("已同步配置包：${summary.message}");
    }

    // Split legacy files supply credentials absent from the profile.
    for (final entry in _legacyAccountFiles.entries) {
      if (!selected.contains(entry.key)) continue;
      final file = files[entry.value];
      if (file == null) continue;
      try {
        if (await backup.importAccount(
          entry.key,
          _legacyFileData(file),
          verifyBilibili: true,
        )) {
          selected.remove(entry.key);
        }
      } catch (e) {
        Log.w("WebDAV 旧版账号恢复失败：${e.runtimeType}");
      }
    }
    if (profile != null) return;

    final settings = files[_userSettingsJsonName];
    if (settings != null) {
      final raw = _legacyFileData(settings);
      if (raw is Map && raw.isNotEmpty) {
        await backup.importLegacyProfileMap(
          {'config': raw},
          overwrite: true,
          options: ProfileImportOptions(
            accounts: selected.isNotEmpty,
            verifyBilibili: true,
            accountSiteIds: selected,
            follows: false,
            histories: false,
            shields: false,
            shieldPresets: false,
          ),
        );
      }
    }
    if (follows) {
      final tags = files[_userTagsJsonName];
      final users = files[_userFollowJsonName];
      if (tags != null) {
        await BulkDataImportService.importFollowTags(
          _legacyFileData(tags),
          overwrite: true,
          onProgress: onProgress,
        );
      }
      if (users != null) {
        await BulkDataImportService.importFollowUsers(
          _legacyFileData(users),
          overwrite: true,
          onProgress: onProgress,
        );
      }
      EventBus.instance.emit(Constant.kUpdateFollow, 0);
    }
    final history = files[_userHistoriesJsonName];
    if (histories && history != null) {
      await BulkDataImportService.importHistories(
        _legacyFileData(history),
        onProgress: onProgress,
      );
      EventBus.instance.emit(Constant.kUpdateHistory, 0);
    }
    final shield = files[_userBlockedWordJsonName];
    if (shields && shield != null) {
      await BulkDataImportService.importShieldValues(
        _legacyFileData(shield),
        onProgress: onProgress,
      );
    }
  }

  Object? _legacyFileData(ArchiveFile file) {
    final decoded = jsonDecode(utf8.decode(file.content));
    return decoded is Map ? decoded['data'] : null;
  }

  // ui控制--密码可见控制
  void changePasswordVisible() {
    passwordVisible.value = !passwordVisible.value;
  }

  void changeIsSyncFollows() {
    isSyncFollows.value = !isSyncFollows.value;
  }

  void changeIsSyncHistories() {
    isSyncHistories.value = !isSyncHistories.value;
  }

  void changeIsSyncBlockWord() {
    isSyncBlockWord.value = !isSyncBlockWord.value;
  }

  void changeIsSyncBilibiliAccount() {
    isSyncBilibiliAccount.value = !isSyncBilibiliAccount.value;
  }

  void changeIsSyncDouyinAccount() {
    isSyncDouyinAccount.value = !isSyncDouyinAccount.value;
  }
}
