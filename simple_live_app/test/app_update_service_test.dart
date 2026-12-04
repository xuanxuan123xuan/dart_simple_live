import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/models/app_update_model.dart';
import 'package:simple_live_app/services/app_update_service.dart';

void main() {
  group('AppUpdateService HAP Store parsing', () {
    test('builds build number from version', () {
      expect(AppUpdateService.buildNumberFromVersion('26.3.20'), 26320);
      expect(AppUpdateService.buildNumberFromVersion('26.3.1'), 26301);
      expect(AppUpdateService.buildNumberFromVersion('bad.version'), 0);
    });

    test('parses app detail into a stable HAP release', () {
      final release = AppUpdateService.parseAppDetail(_appDetail());

      expect(release, isNotNull);
      expect(release!.channel, AppUpdateChannel.stable);
      expect(release.version, '26.4.11');
      expect(release.buildNumber, 26411);
      expect(release.tag, 'v26.4.11');
      expect(release.releaseUrl, contains('detail.php?id=889'));
      expect(release.assets, hasLength(1));

      final asset = release.assets.single;
      expect(asset.platform, AppUpdatePlatform.ohos);
      expect(asset.kind, AppUpdatePackageKind.hap);
      expect(asset.name, 'SimpleLive_26.4.11.hap');
      expect(asset.size, 61349719);
      expect(asset.url, contains('id=889'));
      expect(asset.url, contains('apikey='));
      expect(release.body, '修复一些已知问题');
      expect(release.publishedAt, isNotNull);
    });

    test('keeps apikey already present in download url', () {
      final release = AppUpdateService.parseAppDetail({
        ..._appDetail(),
        'download_url':
            'https://www.sydxky.cn/api-open/download.php?id=889&apikey=keepme',
      });

      expect(release!.assets.single.url, contains('apikey=keepme'));
    });

    test('returns null when version is invalid', () {
      expect(
        AppUpdateService.parseAppDetail({..._appDetail(), 'version': 'dev'}),
        isNull,
      );
    });

    test('returns empty notes when version log is missing', () {
      expect(AppUpdateService.notesForVersion(_appDetail(), '26.4.9'), isEmpty);
    });

    test('detects newer releases against current build', () {
      final service = AppUpdateService();
      final currentBuild = service.currentBuildNumber;
      final nextRelease = _release(
        'v99.4.99',
        buildNumber: currentBuild + 1,
      );
      final currentRelease = _release(
        'v26.3.1',
        buildNumber: currentBuild,
      );

      expect(service.isNewerThanCurrent(nextRelease), isTrue);
      expect(service.isNewerThanCurrent(currentRelease), isFalse);
    });
  });
}

Map<String, dynamic> _appDetail() => {
      'name': 'SimpleLive',
      'version': '26.4.11',
      'size': 61349719,
      'download_url': 'https://www.sydxky.cn/api-open/download.php?id=889',
      'package_updated_at': '2026-12-02 13:21:25',
      'version_logs': [
        {
          'version': '26.4.11',
          'update_notes': '修复一些已知问题',
          'created_at': '2026-12-02 12:15:23',
        },
        {
          'version': '26.4.10',
          'update_notes': '',
          'created_at': '2026-11-20 12:15:23',
        },
      ],
    };

AppUpdateRelease _release(String tag, {required int buildNumber}) {
  return AppUpdateRelease(
    channel: AppUpdateChannel.stable,
    tag: tag,
    version: tag.substring(1),
    buildNumber: buildNumber,
    publishedAt: null,
    assets: const [],
    body: '',
    releaseUrl: 'https://www.sydxky.cn/detail.php?id=889',
  );
}
