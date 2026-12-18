import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('danmu_settings_');
    Hive.init(directory.path);
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<AppSettingsController> loadSettings() async {
    await Get.put(LocalStorageService()).init();
    return Get.put<AppSettingsController>(AppSettingsController());
  }

  Future<void> writeExistingSettings(Map<String, dynamic> values) async {
    final box = await Hive.openBox('LocalStorage');
    await box.putAll(values);
    await box.close();
  }

  test('fresh install seeds the new defaults and keeps edits on restart',
      () async {
    final settings = await loadSettings();
    expect(settings.danmuDensity.value, 30);
    expect(settings.danmuMaxPerSecond.value, 6);
    expect(settings.danmuMaxVisible.value, 24);
    expect(settings.danmuArea.value, 0.3);
    expect(settings.danmuLineCount.value, 4);
    expect(settings.danmuDedupeEnable.value, isTrue);
    expect(settings.danmuDedupeMode.value,
        AppSettingsController.kDanmuDedupeModeUser);

    await settings.setDanmuDensity(75);
    await settings.setDanmuMaxPerSecond(0);
    await settings.setDanmuMaxVisible(42);
    Get.reset();
    await Hive.close();

    final reloaded = await loadSettings();
    expect(reloaded.danmuDensity.value, 75);
    expect(reloaded.danmuMaxPerSecond.value, 0);
    expect(reloaded.danmuMaxVisible.value, 42);
    expect(reloaded.danmuArea.value, 0.3);
    expect(reloaded.danmuDedupeEnable.value, isTrue);
  });

  test('an existing empty box keeps the old defaults', () async {
    await writeExistingSettings({});

    final settings = await loadSettings();
    expect(settings.danmuDensity.value, 100);
    expect(settings.danmuMaxPerSecond.value, 0);
    expect(settings.danmuMaxVisible.value, 0);
    expect(settings.danmuArea.value, 0.8);
    expect(settings.danmuLineCount.value, 8);
    expect(settings.danmuDedupeEnable.value, isFalse);
  });

  test('upgrade preserves explicit settings even without a FirstRun key',
      () async {
    await writeExistingSettings({
      LocalStorageService.kDanmuArea: 0.6,
      LocalStorageService.kDanmuLineCount: 0,
      LocalStorageService.kDanmuDedupeEnable: false,
      LocalStorageService.kDanmuDedupeMode:
          AppSettingsController.kDanmuDedupeModeStrict,
      LocalStorageService.kDanmuDensity: 50,
      LocalStorageService.kDanmuMaxPerSecond: 0,
      LocalStorageService.kDanmuMaxVisible: 36,
    });

    final settings = await loadSettings();
    expect(settings.danmuArea.value, 0.6);
    expect(settings.danmuLineCount.value, 0);
    expect(settings.danmuDedupeEnable.value, isFalse);
    expect(settings.danmuDedupeMode.value,
        AppSettingsController.kDanmuDedupeModeStrict);
    expect(settings.danmuDensity.value, 50);
    expect(settings.danmuMaxPerSecond.value, 0);
    expect(settings.danmuMaxVisible.value, 36);
  });

  test('old backup merge keeps local values and overwrite uses legacy defaults',
      () async {
    final settings = await loadSettings();
    final backup = ProfileBackupService();
    final legacySettings = {LocalStorageService.kDanmuArea: 0.5};

    await backup.importLegacySettingsMap(legacySettings, overwrite: false);
    expect(settings.danmuDensity.value, 30);
    expect(settings.danmuMaxPerSecond.value, 6);
    expect(settings.danmuMaxVisible.value, 24);
    expect(settings.danmuLineCount.value, 4);
    expect(settings.danmuDedupeEnable.value, isTrue);

    await backup.importLegacySettingsMap(legacySettings, overwrite: true);
    expect(settings.danmuArea.value, 0.5);
    expect(settings.danmuDensity.value, 100);
    expect(settings.danmuMaxPerSecond.value, 0);
    expect(settings.danmuMaxVisible.value, 0);
    expect(settings.danmuLineCount.value, 8);
    expect(settings.danmuDedupeEnable.value, isFalse);
  });

  test(
      'settings backup restores fresh defaults and an explicit unlimited value',
      () async {
    final settings = await loadSettings();
    await settings.setDanmuMaxVisible(0);
    Utils.packageInfo = PackageInfo(
      appName: 'Simple Live',
      packageName: 'com.simplelive.app',
      version: '1.0.0',
      buildNumber: '1',
    );
    final backup = ProfileBackupService();
    final exported = backup.exportProfileMap(
      options: const ProfileExportOptions(
        accounts: false,
        shields: false,
        shieldPresets: false,
        follows: false,
        histories: false,
      ),
    );
    await backup.importLegacySettingsMap({});
    expect(settings.danmuDensity.value, 100);
    expect(settings.danmuDedupeEnable.value, isFalse);

    await backup.importProfileMap(
      jsonDecode(jsonEncode(exported)) as Map<String, dynamic>,
      overwrite: true,
      options: const ProfileImportOptions(
        accounts: false,
        shields: false,
        shieldPresets: false,
        follows: false,
        histories: false,
      ),
    );
    expect(settings.danmuDensity.value, 30);
    expect(settings.danmuMaxPerSecond.value, 6);
    expect(settings.danmuMaxVisible.value, 0);
    expect(settings.danmuArea.value, 0.3);
    expect(settings.danmuLineCount.value, 4);
    expect(settings.danmuDedupeEnable.value, isTrue);
  });
}
