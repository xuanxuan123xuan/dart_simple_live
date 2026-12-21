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

enum WebDAVRestoreItem {
  settings('应用设置'),
  follows('关注列表和标签'),
  histories('播放历史'),
  shields('弹幕屏蔽规则和预设'),
  bilibili('哔哩哔哩账号', siteId: Constant.kBiliBili),
  douyin('抖音账号', siteId: Constant.kDouyin),
  kuaishou('快手账号池', siteId: Constant.kKuaishou),
  huya('虎牙账号', siteId: Constant.kHuya),
  douyu('斗鱼账号', siteId: Constant.kDouyu),
  xiaohongshu('小红书账号', siteId: Constant.kXiaohongshu);

  const WebDAVRestoreItem(this.label, {this.siteId});

  final String label;
  final String? siteId;
}

class RemoteSyncWebDAVController extends BaseController {
  // ui
  var passwordVisible = true.obs;
  final restoreItems =
      WebDAVRestoreItem.values.where((item) => item.siteId == null).toSet().obs;
  final overwriteFollows = false.obs;
  bool _recovering = false;
  final lastRecoverSummary = ''.obs;

  // 上传范围独立于本次恢复选择。
  var isSyncFollows = true.obs;
  var isSyncHistories = true.obs;
  var isSyncBlockWord = true.obs;
  var isSyncBilibiliAccount = false.obs;
  var isSyncDouyinAccount = false.obs;
  final isSyncKuaishouAccount = false.obs;
  final isSyncHuyaAccount = false.obs;
  final isSyncDouyuAccount = false.obs;
  final isSyncXiaohongshuAccount = false.obs;

  Set<String> get _selectedAccountSiteIds => {
        if (isSyncBilibiliAccount.value) SyncAccountType.bilibili,
        if (isSyncDouyinAccount.value) SyncAccountType.douyin,
        if (isSyncKuaishouAccount.value) SyncAccountType.kuaishou,
        if (isSyncHuyaAccount.value) SyncAccountType.huya,
        if (isSyncDouyuAccount.value) SyncAccountType.douyu,
        if (isSyncXiaohongshuAccount.value) SyncAccountType.xiaohongshu,
      };

  late DAVClient davClient;
  var user = "--".obs;
  var lastRecoverTime = "--".obs;
  var lastUploadTime = "--".obs;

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

  static const _legacyAccountFiles = {
    SyncAccountType.bilibili: _userBilibiliAccountJsonName,
    SyncAccountType.douyin: _userDouyinAccountJsonName,
  };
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
    final accounts = WebDAVRestoreItem.values
        .where((item) => _selectedAccountSiteIds.contains(item.siteId))
        .map((item) => item.label)
        .join('、');
    final warning = accounts.isEmpty ? '' : '\n将同时上传登录信息（$accounts），请确认云端可信。';
    if (!await Utils.showAlertDialog(
      '上传将替换云端备份。其他设备有改动时，请先恢复并合并关注和标签。$warning',
      title: '确认上传',
    )) {
      return;
    }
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
  static ProfileImportOptions restoreProfileOptions(
      Set<WebDAVRestoreItem> selection,
      {bool overwriteFollows = false}) {
    final sites =
        selection.map((item) => item.siteId).whereType<String>().toSet();
    final shields = selection.contains(WebDAVRestoreItem.shields);
    return ProfileImportOptions(
      settings: selection.contains(WebDAVRestoreItem.settings),
      accounts: sites.isNotEmpty,
      verifyBilibili: true,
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
      await restoreBackupArchive(archive,
          selection: selection, onProgress: SyncProgressDialog.update);
      SmartDialog.showToast('同步完成：${lastRecoverSummary.value}');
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
    Set<WebDAVRestoreItem>? selection,
    SyncProgressCallback? onProgress,
  }) async {
    final scope = selection ??
        {
          WebDAVRestoreItem.settings,
          if (isSyncFollows.value) WebDAVRestoreItem.follows,
          if (isSyncHistories.value) WebDAVRestoreItem.histories,
          if (isSyncBlockWord.value) WebDAVRestoreItem.shields,
          for (final item in WebDAVRestoreItem.values)
            if (_selectedAccountSiteIds.contains(item.siteId)) item,
        };
    if (scope.isEmpty) return;
    final options =
        restoreProfileOptions(scope, overwriteFollows: overwriteFollows.value);
    final selected = {...?options.accountSiteIds};
    final results = <String>[];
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
      final inspection =
          backup.inspectProfileJson(utf8.decode(profile.content));
      final summary = await backup.importInspectedProfile(
        inspection,
        overwrite: true,
        options: options,
        onProgress: onProgress,
      );
      results.add(summary.message);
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
          results
              .add(scope.firstWhere((item) => item.siteId == entry.key).label);
        }
      } catch (e) {
        Log.w("WebDAV 旧版账号恢复失败：${e.runtimeType}");
      }
    }
    if (profile != null) {
      lastRecoverSummary.value = results.join('；');
      return;
    }

    final settings = files[_userSettingsJsonName];
    if (settings != null && (options.settings || selected.isNotEmpty)) {
      final raw = _legacyFileData(settings);
      if (raw is Map && raw.isNotEmpty) {
        final summary = await backup.importLegacyProfileMap(
          {'config': raw},
          overwrite: true,
          options: ProfileImportOptions(
            settings: options.settings,
            accounts: selected.isNotEmpty,
            verifyBilibili: true,
            accountSiteIds: selected,
            follows: false,
            histories: false,
            shields: false,
            shieldPresets: false,
          ),
        );
        results.add(summary.message);
      }
    }
    if (options.follows) {
      final tags = files[_userTagsJsonName];
      final users = files[_userFollowJsonName];
      if (users != null) {
        await BulkDataImportService.importFollowUsers(
          _legacyFileData(users),
          overwrite: options.overwriteFollows ?? false,
          onProgress: onProgress,
        );
      }
      if (tags != null) {
        await BulkDataImportService.importFollowTags(
          _legacyFileData(tags),
          overwrite: options.overwriteFollows ?? false,
          onProgress: onProgress,
        );
      }
      if (tags != null || users != null) {
        results.add(WebDAVRestoreItem.follows.label);
        EventBus.instance.emit(Constant.kUpdateFollow, 0);
      }
    }
    final history = files[_userHistoriesJsonName];
    if (options.histories && history != null) {
      await BulkDataImportService.importHistories(
        _legacyFileData(history),
        onProgress: onProgress,
      );
      results.add(WebDAVRestoreItem.histories.label);
      EventBus.instance.emit(Constant.kUpdateHistory, 0);
    }
    final shield = files[_userBlockedWordJsonName];
    if (options.shields && shield != null) {
      await BulkDataImportService.importShieldValues(
        _legacyFileData(shield),
        onProgress: onProgress,
      );
      results.add(WebDAVRestoreItem.shields.label);
    }
    if (results.isEmpty) {
      throw const FormatException('备份中没有所选数据');
    }
    lastRecoverSummary.value = results.join('；');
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
