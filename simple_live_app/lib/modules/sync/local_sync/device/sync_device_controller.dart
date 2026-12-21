import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/requests/sync_client_request.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/huya_account_service.dart';
import 'package:simple_live_app/services/douyin_account_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_app/services/xiaohongshu_account_service.dart';
import 'package:simple_live_app/widgets/sync_progress_dialog.dart';
import 'package:simple_live_app/widgets/sync_mode_dialog.dart';
import 'package:simple_live_core/simple_live_core.dart';

class SyncDeviceController extends BaseController {
  final SyncClinet client;
  final SyncClientInfoModel info;
  SyncDeviceController({required this.client, required this.info});
  SyncClientRequest request = SyncClientRequest();

  Set<String> get _accountSiteIdsForTarget {
    final targetTypes = info.supportedAccountTypes.toSet();
    if (targetTypes.isEmpty) {
      // Older receivers only understand the original account set.
      return {
        SyncAccountType.bilibili,
        SyncAccountType.douyin,
        SyncAccountType.kuaishou,
      };
    }
    return targetTypes.where(SyncAccountType.values.contains).toSet();
  }

  Future<String?> _syncTemporaryProfile({
    required bool overlay,
    required String label,
    required ProfileExportOptions options,
    Set<String>? sites,
  }) async {
    TemporaryProfilePackage? package;
    try {
      SyncProgressDialog.update(SyncProgress(stage: "生成$label配置包"));
      package =
          await ProfileBackupService.instance.createTemporaryProfilePackage(
        options: options,
        accountSiteIds: sites ?? _accountSiteIdsForTarget,
      );
      final itemCount = _selectedProfileItemCount(package);
      final summary = _profileSummaryMessage(package);
      Log.i(
        "本地发送$label配置包：$summary bytes=${package.byteLength} path=${package.file.path}",
      );
      if (itemCount <= 0) {
        SmartDialog.showToast("本机没有可同步的$label，已取消发送");
        return null;
      }
      SyncProgressDialog.update(SyncProgress(
        stage: "发送$label配置包",
        current: 0,
        total: package.byteLength,
        message: summary,
      ));
      return await request.syncProfile(
        client,
        await package.readAsString(),
        overlay: overlay,
      );
    } finally {
      try {
        await package?.delete();
      } catch (e) {
        Log.w("删除临时同步配置包失败：$e");
      }
    }
  }

  int _selectedProfileItemCount(TemporaryProfilePackage package) {
    final summary = package.summary;
    final options = package.options;
    var count = 0;
    if (options.settings) {
      count += _summaryInt(summary, "settingCount");
    }
    if (options.accounts) {
      count += _summaryInt(summary, "accountCount");
    }
    if (options.shields) {
      count += _profileShieldCount(summary);
    }
    if (options.shieldPresets) {
      count += _summaryInt(summary, "shieldPresetCount");
    }
    if (options.follows) {
      count += _summaryInt(summary, "followUserCount");
      count += _summaryInt(summary, "followTagCount");
    }
    if (options.histories) {
      count += _summaryInt(summary, "historyCount");
    }
    return count;
  }

  int _summaryInt(Map<String, dynamic> summary, String key) {
    return (summary[key] as num?)?.toInt() ?? 0;
  }

  String _profileSummaryMessage(TemporaryProfilePackage package) {
    final summary = package.summary;
    final options = package.options;
    final parts = <String>[];
    if (options.settings) {
      parts.add("设置 ${_summaryInt(summary, "settingCount")} 项");
    }
    if (options.follows) {
      parts.add("关注 ${_summaryInt(summary, "followUserCount")} 个");
      parts.add("标签 ${_summaryInt(summary, "followTagCount")} 个");
    }
    if (options.histories) {
      parts.add("历史 ${_summaryInt(summary, "historyCount")} 条");
    }
    if (options.shields) {
      parts.add("屏蔽 ${_profileShieldCount(summary)} 项");
    }
    if (options.shieldPresets) {
      parts.add("预设 ${_summaryInt(summary, "shieldPresetCount")} 个");
    }
    if (options.accounts) {
      parts.add("账号 ${_summaryInt(summary, "accountCount")} 个");
    }
    if (parts.isEmpty) {
      return "没有选择同步内容";
    }
    return "将发送：${parts.join("，")}";
  }

  int _profileShieldCount(Map<String, dynamic> summary) {
    final rawCount = _summaryInt(summary, "rawShieldCount");
    if (rawCount > 0) {
      return rawCount;
    }
    return _summaryInt(summary, "keywordShieldCount") +
        _summaryInt(summary, "userShieldCount");
  }

  Future<void> _sendProfilePackage({
    required String label,
    required String successMessage,
    required ProfileExportOptions options,
  }) async {
    try {
      final overlay = await chooseSyncMode(label);
      if (overlay == null) return;
      SyncProgressDialog.show(SyncProgress(stage: "准备同步$label"));
      final receipt = await _syncTemporaryProfile(
        overlay: overlay,
        label: label,
        options: options,
      );
      if (receipt != null) {
        SmartDialog.showToast("$successMessage：$receipt");
      }
    } catch (e) {
      SmartDialog.showToast("同步失败：${exceptionToString(e)}");
      Log.e("同步$label失败：$e", StackTrace.current);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  void _sendCompleteProfilePackage() async {
    try {
      final overlay = await chooseSyncMode('完整配置包');
      if (overlay == null) return;
      SyncProgressDialog.show(const SyncProgress(stage: "同步配置包"));
      final receipt = await _syncTemporaryProfile(
        overlay: overlay,
        label: "完整",
        options: const ProfileExportOptions(accounts: false),
      );
      if (receipt != null) {
        SmartDialog.showToast("已同步配置包：$receipt");
      }
    } catch (e) {
      SmartDialog.showToast("同步失败：${exceptionToString(e)}");
      Log.e("同步配置包失败：$e", StackTrace.current);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  void syncFollowAndTag() {
    _sendProfilePackage(
      label: "关注",
      successMessage: "已同步关注列表和标签",
      options: const ProfileExportOptions(
        settings: false,
        accounts: false,
        shields: false,
        shieldPresets: false,
        follows: true,
        histories: false,
      ),
    );
  }

  void syncProfile() {
    _sendCompleteProfilePackage();
  }

  void syncHistory() {
    _sendProfilePackage(
      label: "历史",
      successMessage: "已同步历史记录",
      options: const ProfileExportOptions(
        settings: false,
        accounts: false,
        shields: false,
        shieldPresets: false,
        follows: false,
        histories: true,
      ),
    );
  }

  void syncBlockedWord() {
    _sendProfilePackage(
      label: "屏蔽词",
      successMessage: "已同步屏蔽词",
      options: const ProfileExportOptions(
        settings: false,
        accounts: false,
        shields: true,
        shieldPresets: false,
        follows: false,
        histories: false,
      ),
    );
  }

  void syncBiliAccount() async {
    if (!await Utils.showAlertDialog('是否向此设备发送哔哩哔哩账号登录信息？', title: '发送账号')) {
      return;
    }
    try {
      if (!BiliBiliAccountService.instance.logined.value) {
        SmartDialog.showToast("未登录哔哩哔哩");
        return;
      }
      SyncProgressDialog.show(const SyncProgress(stage: "同步哔哩哔哩账号"));

      await request.syncBiliAccount(
          client, BiliBiliAccountService.instance.cookie);
      SmartDialog.showToast("已同步哔哩哔哩账号");
    } catch (e) {
      SmartDialog.showToast("同步失败：${exceptionToString(e)}");
      Log.e("同步哔哩哔哩账号失败：$e", StackTrace.current);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  void syncDouyinAccount() async {
    if (!await Utils.showAlertDialog('是否向此设备发送抖音账号登录信息？', title: '发送账号')) {
      return;
    }
    try {
      if (!DouyinAccountService.instance.hasCookie.value) {
        SmartDialog.showToast("未配置抖音 Cookie");
        return;
      }
      SyncProgressDialog.show(const SyncProgress(stage: "同步抖音账号"));

      await request.syncDouyinAccount(
          client, DouyinAccountService.instance.cookie);
      SmartDialog.showToast("已同步抖音账号");
    } catch (e) {
      SmartDialog.showToast("同步失败：${exceptionToString(e)}");
      Log.e("同步抖音账号失败：$e", StackTrace.current);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  bool _targetSupportsNewAccount(String accountType, String label) {
    if (info.supportsAccountType(accountType)) {
      return true;
    }
    SmartDialog.showToast("此设备不支持同步$label账号");
    return false;
  }

  void syncDouyuAccount() async {
    if (!await Utils.showAlertDialog('是否向此设备发送斗鱼账号登录信息？', title: '发送账号')) {
      return;
    }
    if (!_targetSupportsNewAccount(SyncAccountType.douyu, "斗鱼")) {
      return;
    }
    final account = DouyuAccountService.instance;
    if (!account.hasCookie.value) {
      SmartDialog.showToast("未配置斗鱼 Cookie");
      return;
    }
    try {
      SyncProgressDialog.show(const SyncProgress(stage: "同步斗鱼账号"));
      await request.syncDouyuAccount(client, account.cookie);
      SmartDialog.showToast("已同步斗鱼账号");
    } catch (e) {
      SmartDialog.showToast("同步失败：${exceptionToString(e)}");
      Log.e("同步斗鱼账号失败：$e", StackTrace.current);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  Future<void> syncKuaishouAccount() async {
    if (!_targetSupportsNewAccount(SyncAccountType.kuaishou, '快手')) return;
    if (!await Utils.showAlertDialog('是否向此设备发送快手主账号和备用账号登录信息？',
        title: '发送账号')) {
      return;
    }
    try {
      SyncProgressDialog.show(const SyncProgress(stage: '同步快手账号'));
      final receipt = await _syncTemporaryProfile(
        overlay: false,
        label: '快手账号',
        sites: {SyncAccountType.kuaishou},
        options: const ProfileExportOptions(
            settings: false,
            shields: false,
            shieldPresets: false,
            follows: false,
            histories: false),
      );
      if (receipt != null) SmartDialog.showToast('已同步快手账号');
    } catch (e) {
      SmartDialog.showToast('同步失败：${exceptionToString(e)}');
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  void syncHuyaAccount() async {
    if (!_targetSupportsNewAccount(SyncAccountType.huya, '虎牙')) return;
    final account = HuyaAccountService.instance;
    if (!account.hasCookie.value) {
      SmartDialog.showToast('未配置虎牙 Cookie');
      return;
    }
    if (!await Utils.showAlertDialog('是否向此设备发送虎牙账号登录信息？', title: '发送账号')) {
      return;
    }
    try {
      SyncProgressDialog.show(const SyncProgress(stage: '同步虎牙账号'));
      await request.syncHuyaAccount(client, account.cookie);
      SmartDialog.showToast('已同步虎牙账号');
    } catch (e) {
      SmartDialog.showToast('同步失败：${exceptionToString(e)}');
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  void syncXiaohongshuAccount() async {
    if (!await Utils.showAlertDialog('是否向此设备发送小红书账号登录信息？', title: '发送账号')) {
      return;
    }
    if (!_targetSupportsNewAccount(SyncAccountType.xiaohongshu, "小红书")) {
      return;
    }
    final account = XiaohongshuAccountService.instance;
    if (!account.hasCookie.value) {
      SmartDialog.showToast("未配置小红书 Cookie");
      return;
    }
    try {
      SyncProgressDialog.show(const SyncProgress(stage: "同步小红书账号"));
      await request.syncXiaohongshuAccount(client, account.cookie);
      SmartDialog.showToast("已同步小红书账号");
    } catch (e) {
      SmartDialog.showToast("同步失败：${exceptionToString(e)}");
      Log.e("同步小红书账号失败：$e", StackTrace.current);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }
}
