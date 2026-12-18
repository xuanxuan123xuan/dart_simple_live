import 'package:get/get.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/generated/app_version.g.dart';
import 'package:simple_live_app/models/app_update_model.dart';
import 'package:simple_live_app/requests/http_client.dart' as requests;
import 'package:simple_live_app/requests/http_error.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

/// 应用更新服务。
///
/// 从 HAP Store 公开详情页获取 SimpleLive 的版本和更新日志。
/// 更新通道固定为 stable，界面不再提供 dev 通道切换。
class AppUpdateService {
  AppUpdateService({
    requests.HttpClient? httpClient,
  }) : _httpClient = httpClient ?? requests.HttpClient.instance;

  static const appDetailPageUrl = 'https://www.sydxky.cn/detail.php?id=889';

  static const _autoCheckEnabledKey = 'AppUpdateAutoCheckEnabled';
  static const _legacyPreferredChannelKey = 'AppUpdatePreferredChannel';

  static final instance = AppUpdateService();

  final requests.HttpClient _httpClient;

  final RxBool autoCheckEnabled = true.obs;
  final RxBool backgroundChecking = false.obs;
  final RxBool updateAvailable = false.obs;
  final RxnString updateVersion = RxnString();
  final Rxn<DateTime> lastCheckedAt = Rxn<DateTime>();
  final Rxn<AppUpdateCatalog> latestCatalog = Rxn<AppUpdateCatalog>();
  final Rxn<AppUpdateRelease> latestRelease = Rxn<AppUpdateRelease>();
  final RxnString lastErrorMessage = RxnString();

  Future<void> init() async {
    autoCheckEnabled.value = LocalStorageService.instance.getValue(
      _autoCheckEnabledKey,
      true,
    );
    // 更新通道固定为 stable，清掉旧版本残留的通道偏好。
    await LocalStorageService.instance.removeValue(_legacyPreferredChannelKey);
  }

  /// 更新通道固定为 stable。
  AppUpdateChannel get defaultChannel => AppUpdateChannel.stable;

  int get currentBuildNumber =>
      int.tryParse(GeneratedAppVersion.buildNumber) ??
      int.tryParse(Utils.packageInfo.buildNumber) ??
      0;

  String get currentVersion => GeneratedAppVersion.fullVersion;

  Future<void> setAutoCheckEnabled(bool enabled) async {
    autoCheckEnabled.value = enabled;
    await LocalStorageService.instance.setValue(
      _autoCheckEnabledKey,
      enabled,
    );
  }

  bool isNewerThanCurrent(AppUpdateRelease release) {
    return release.buildNumber > currentBuildNumber;
  }

  Future<AppUpdateCheckResult> checkForUpdates() async {
    final catalog = await fetchCatalog();
    final release = catalog.stable;
    recordCheckResult(
      catalog: catalog,
      release: release,
      checkedAt: DateTime.now(),
    );
    return AppUpdateCheckResult(
      catalog: catalog,
      selectedChannel: AppUpdateChannel.stable,
      release: release,
      hasUpdate: release != null && isNewerThanCurrent(release),
    );
  }

  Future<void> checkUpdatesInBackground() async {
    if (!autoCheckEnabled.value || backgroundChecking.value) {
      return;
    }
    backgroundChecking.value = true;
    lastErrorMessage.value = null;
    try {
      final result = await checkForUpdates();
      if (result.hasUpdate) {
        Log.i('发现新版本 ${result.release!.version}');
      }
    } catch (e, stackTrace) {
      Log.logPrint('自动检查更新失败: $e\n$stackTrace');
      lastErrorMessage.value = e.toString();
    } finally {
      backgroundChecking.value = false;
    }
  }

  void recordCheckResult({
    required AppUpdateCatalog catalog,
    required AppUpdateRelease? release,
    required DateTime checkedAt,
  }) {
    latestCatalog.value = catalog;
    latestRelease.value = release;
    lastCheckedAt.value = checkedAt;
    final hasNewVersion = release != null && isNewerThanCurrent(release);
    updateAvailable.value = hasNewVersion;
    updateVersion.value = hasNewVersion ? release.version : null;
  }

  Future<AppUpdateCatalog> fetchCatalog() async {
    final String page;
    try {
      page = await _httpClient.getText(
        appDetailPageUrl,
        header: const {'Accept': 'text/html'},
      );
    } on HttpError catch (error) {
      throw AppUpdateException('无法获取 HAP Store 详情页：$error');
    }
    final release = parseAppDetail(page);
    if (release == null) {
      throw const AppUpdateException('未能从 HAP Store 详情页读取版本号，请打开应用详情查看。');
    }
    return AppUpdateCatalog(stable: release, dev: null);
  }

  static AppUpdateRelease? parseAppDetail(String page) {
    final document = html.parse(page);
    // 只读取应用信息区的版本，避免误用历史记录或推荐应用中的版本号。
    final versionPattern = RegExp(r'^[vV]?(\d+\.\d+\.\d+)$');
    String? version;
    for (final item in document.querySelectorAll(
      '.app-meta .meta-item, .detail-sticky-meta > span',
    )) {
      version = versionPattern.firstMatch(item.text.trim())?.group(1);
      if (version != null) break;
    }
    if (version == null) return null;
    final buildNumber = buildNumberFromVersion(version);
    if (buildNumber == 0) return null;

    DateTime? publishedAt;
    var notes = '';
    for (final item in document.querySelectorAll('.version-log-item')) {
      final label = item.querySelector('.version-log-version')?.text.trim();
      final logVersion = label?.replaceFirst(RegExp(r'^版本\s*[vV]?'), '');
      if (logVersion != version) continue;
      publishedAt = DateTime.tryParse(
        item.querySelector('.version-log-date')?.text.trim() ?? '',
      );
      notes = _notesText(item.querySelector('.version-log-notes'));
      break;
    }

    return AppUpdateRelease(
      channel: AppUpdateChannel.stable,
      tag: 'v$version',
      version: version,
      buildNumber: buildNumber,
      publishedAt: publishedAt,
      body: notes,
      releaseUrl: appDetailPageUrl,
    );
  }

  static String _notesText(dom.Element? notes) {
    if (notes == null) return '';
    for (final br in notes.querySelectorAll('br')) {
      br.replaceWith(dom.Text('\n'));
    }
    for (final block in notes.querySelectorAll('p, li, div')) {
      block.append(dom.Text('\n'));
    }
    return notes.text.trim();
  }

  static int buildNumberFromVersion(String version) {
    final parts = version.split('.').map(int.tryParse).toList();
    if (parts.length != 3 || parts.any((item) => item == null)) {
      return 0;
    }
    return parts[0]! * 1000 + parts[1]! * 100 + parts[2]!;
  }
}

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.catalog,
    required this.selectedChannel,
    required this.release,
    required this.hasUpdate,
  });

  final AppUpdateCatalog catalog;
  final AppUpdateChannel selectedChannel;
  final AppUpdateRelease? release;
  final bool hasUpdate;
}
