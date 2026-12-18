import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/models/app_update_model.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:url_launcher/url_launcher_string.dart';

class AppUpdateController extends GetxController {
  AppUpdateController({AppUpdateService? service})
      : _service = service ?? AppUpdateService.instance;

  final AppUpdateService _service;

  Rxn<AppUpdateRelease> get selectedRelease => _service.latestRelease;
  Rxn<DateTime> get checkedAt => _service.lastCheckedAt;
  final RxBool loading = false.obs;
  final RxnString errorMessage = RxnString();

  RxBool get autoCheckEnabled => _service.autoCheckEnabled;

  int get currentBuildNumber => _service.currentBuildNumber;

  String get currentVersion => _service.currentVersion;

  bool get hasUpdate {
    final release = selectedRelease.value;
    return release != null && _service.isNewerThanCurrent(release);
  }

  String get statusText {
    final release = selectedRelease.value;
    if (release == null) {
      return '尚未检查';
    }
    if (_service.isNewerThanCurrent(release)) {
      return '发现新版本';
    }
    if (release.buildNumber == currentBuildNumber) {
      return '已是最新';
    }
    return '本地版本高于远端';
  }

  Future<void> setAutoCheckEnabled(bool enabled) async {
    await _service.setAutoCheckEnabled(enabled);
  }

  Future<void> checkUpdates() async {
    if (loading.value) {
      return;
    }
    loading.value = true;
    errorMessage.value = null;
    try {
      await _service.checkForUpdates();
      if (selectedRelease.value == null) {
        SmartDialog.showToast('商店暂无可用版本');
      } else if (hasUpdate) {
        SmartDialog.showToast('发现 ${selectedRelease.value!.version}');
      } else {
        SmartDialog.showToast('已是最新版本');
      }
    } catch (e, stackTrace) {
      Log.logPrint('检查更新失败: $e\n$stackTrace');
      errorMessage.value = e.toString();
      SmartDialog.showToast('检查更新失败');
    } finally {
      loading.value = false;
    }
  }

  Future<void> openReleasePage() async {
    try {
      final opened = await launchUrlString(
        AppUpdateService.appDetailPageUrl,
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (error) {
      Log.logPrint('打开 HAP Store 失败: $error');
    }
    SmartDialog.showToast('无法打开 HAP Store 详情页');
  }
}
