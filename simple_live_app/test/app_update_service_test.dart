import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:simple_live_app/models/app_update_model.dart';
import 'package:simple_live_app/modules/mine/update/app_update_controller.dart';
import 'package:simple_live_app/modules/mine/update/app_update_page.dart';
import 'package:simple_live_app/requests/http_client.dart';
import 'package:simple_live_app/services/app_update_service.dart';

const _detailUrl = 'https://www.sydxky.cn/detail.php?id=889';
const _page = '''
<div class="app-meta">
  <div class="meta-item"><span>57.78 MB</span></div>
  <div class="meta-item"><i class="fas fa-code-branch"></i>
    <span>v26.4.12</span>
  </div>
</div>
<div class="version-logs" id="versionLogsContainer">
  <div class="version-log-item">
    <span class="version-log-version">版本 26.4.1</span>
    <div class="version-log-notes">旧版本日志</div>
  </div>
  <div class="version-log-item">
    <div class="version-log-header">
      <span class="version-log-version">版本 26.4.12</span>
      <span class="version-log-date">2026-12-18 01:03</span>
    </div>
    <div class="version-log-notes"><p>新增录制<br>优化 A &amp; B</p><p>修复<strong>闪退</strong></p></div>
  </div>
</div>
''';

void main() {
  testWidgets('download opens only the public store page externally',
      (tester) async {
    final service = AppUpdateService();
    Get.put(AppUpdateController(service: service));
    addTearDown(() => Get.reset());
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call);
      return true;
    });
    await tester.pumpWidget(const GetMaterialApp(home: AppUpdatePage()));
    expect(find.text('应用详情'), findsOneWidget);
    service.latestRelease.value = AppUpdateService.parseAppDetail(_page);
    await tester.pumpAndSettle();
    await tester.tap(find.text('前往下载'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'launch');
    expect(calls.single.arguments['url'], _detailUrl);
    expect(calls.single.arguments['useWebView'], isFalse);
  });

  group('AppUpdateService HAP Store', () {
    test('builds build number from version', () {
      expect(AppUpdateService.buildNumberFromVersion('26.3.20'), 26320);
      expect(AppUpdateService.buildNumberFromVersion('26.3.1'), 26301);
      expect(AppUpdateService.buildNumberFromVersion('bad.version'), 0);
    });

    test('reads the public page and matches notes to the current version',
        () async {
      final client = HttpClient();
      client.dio.interceptors.clear();
      client.dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.method, 'GET');
          expect(options.uri.toString(), _detailUrl);
          expect(options.headers.containsKey('Authorization'), isFalse);
          expect(options.responseType, ResponseType.plain);
          handler.resolve(Response(requestOptions: options, data: _page));
        },
      ));
      final service = AppUpdateService(httpClient: client);
      final result = await service.checkForUpdates();
      final release = result.release!;
      expect(service.latestRelease.value, same(release));
      expect(release.channel, AppUpdateChannel.stable);
      expect(release.version, '26.4.12');
      expect(release.buildNumber, 26412);
      expect(release.tag, 'v26.4.12');
      expect(release.releaseUrl, _detailUrl);
      expect(release.body, '新增录制\n优化 A & B\n修复闪退');
      expect(release.publishedAt, DateTime(2026, 12, 18, 1, 3));
    });

    test('never attributes older notes to a new release', () {
      final release = AppUpdateService.parseAppDetail(
        _page.replaceFirst('v26.4.12', 'v26.4.13'),
      )!;
      expect(release.version, '26.4.13');
      expect(release.body, isEmpty);
      expect(release.publishedAt, isNull);
    });

    test('uses the sticky app metadata when the main section is missing', () {
      final release = AppUpdateService.parseAppDetail('''
        <div class="detail-sticky-meta">
          <span><i class="fas fa-code-branch"></i> v26.4.12</span>
        </div>
      ''');
      expect(release!.version, '26.4.12');
      expect(release.body, isEmpty);
    });

    test('ignores unrelated numbers and history when metadata is invalid', () {
      expect(AppUpdateService.parseAppDetail('<p>v99.4.99</p>'), isNull);
      expect(
          AppUpdateService.parseAppDetail(
            _page.replaceFirst('v26.4.12', 'dev'),
          ),
          isNull);
    });

    test('detects newer releases against current build', () {
      final service = AppUpdateService();
      final currentBuild = service.currentBuildNumber;
      final nextRelease = _release(currentBuild + 1);
      final currentRelease = _release(currentBuild);
      expect(service.isNewerThanCurrent(nextRelease), isTrue);
      expect(service.isNewerThanCurrent(currentRelease), isFalse);
    });
  });
}

AppUpdateRelease _release(int buildNumber) => AppUpdateRelease(
      channel: AppUpdateChannel.stable,
      tag: 'v26.4.12',
      version: '26.4.12',
      buildNumber: buildNumber,
      publishedAt: null,
      body: '',
      releaseUrl: _detailUrl,
    );
