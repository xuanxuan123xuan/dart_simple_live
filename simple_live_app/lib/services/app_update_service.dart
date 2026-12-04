import 'dart:io';

import 'package:get/get.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/generated/app_version.g.dart';
import 'package:simple_live_app/models/app_update_model.dart';
import 'package:simple_live_app/requests/http_client.dart' as requests;
import 'package:simple_live_app/requests/http_error.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

/// 应用更新服务。
///
/// 更新信息统一从 HAP Store 的开放 API 获取（应用 ID 889 / SimpleLive）。
/// 更新通道固定为 stable，界面不再提供 dev 通道切换。
class AppUpdateService {
  AppUpdateService({
    requests.HttpClient? httpClient,
  }) : _httpClient = httpClient ?? requests.HttpClient.instance;

  /// 商店应用 ID。
  static const appId = 889;

  /// 开放 API 专用 APIKEY。
  static const appApiKey =
      'hso_dc9114fae28ab7a7a55b0a19cbed96405e0228a458909458965028d3d7520b09';

  /// 应用详情查询接口。
  static const appDetailApiUrl =
      'https://www.sydxky.cn/api-open/app_detail.php';

  /// 安装包下载接口，需要附带 APIKEY 才会重定向到安装包。
  static const appDownloadApiUrl =
      'https://www.sydxky.cn/api-open/download.php';

  /// 商店应用详情页，供“应用详情”入口打开。
  static const appDetailPageUrl = 'https://www.sydxky.cn/detail.php';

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
    final app = await _fetchAppDetail();
    final release = parseAppDetail(app);
    if (release == null) {
      throw const AppUpdateException('应用详情缺少有效的版本信息');
    }
    return AppUpdateCatalog(stable: release, dev: null);
  }

  Future<Map<String, dynamic>> _fetchAppDetail() async {
    dynamic result;
    try {
      result = await _httpClient.getJson(
        appDetailApiUrl,
        queryParameters: {
          'id': appId,
          'apikey': appApiKey,
        },
        header: const {
          'Accept': 'application/json',
        },
        sensitive: true,
      );
    } on HttpError catch (error) {
      throw AppUpdateException(_formatFetchError(error));
    }
    if (result is! Map) {
      throw const AppUpdateException('应用详情接口返回格式异常');
    }

    final payload = Map<String, dynamic>.from(result);
    final message = (payload['message'] as String? ?? '').trim();
    final data = payload['data'];
    final app = data is Map ? data['app'] : null;
    if (payload['status'] != 'success' || app is! Map) {
      throw AppUpdateException(
        message.isEmpty ? '应用详情接口返回异常' : message,
      );
    }
    return Map<String, dynamic>.from(app);
  }

  String _formatFetchError(HttpError error) {
    if (error.statusCode == 401 || error.statusCode == 403) {
      return 'HAP Store 鉴权失败，APIKEY 可能无效或已重置。';
    }
    if (error.statusCode == 400 || error.statusCode == 404) {
      return '应用 ID $appId 无效，应用详情接口返回 ${error.statusCode}。';
    }
    final message = error.toString();
    if (message.contains('连接失败') ||
        message.contains('连接超时') ||
        message.contains('接收超时') ||
        message.contains('发送GET请求失败')) {
      return '无法连接 HAP Store，请检查网络后重试。';
    }
    return '获取应用详情失败：$message';
  }

  /// 把 [app_detail.php] 返回的 `data.app` 转换成发版信息。
  static AppUpdateRelease? parseAppDetail(Map<String, dynamic> app) {
    final version = (app['version'] as String? ?? '').trim();
    final buildNumber = buildNumberFromVersion(version);
    if (buildNumber == 0) {
      return null;
    }

    final publishedAt = _parseDateTime(app['package_updated_at']) ??
        _parseDateTime(app['updated_at']);
    final appName = (app['name'] as String? ?? '').trim();
    final fileName = '${appName.isEmpty ? 'SimpleLive' : appName}_$version.hap';

    return AppUpdateRelease(
      channel: AppUpdateChannel.stable,
      tag: 'v$version',
      version: version,
      buildNumber: buildNumber,
      publishedAt: publishedAt,
      assets: [
        AppUpdateAsset(
          name: fileName,
          url: downloadUrlFor(app),
          platform: AppUpdatePlatform.ohos,
          kind: AppUpdatePackageKind.hap,
          size: (app['size'] as num?)?.toInt(),
        ),
      ],
      body: notesForVersion(app, version),
      releaseUrl: '$appDetailPageUrl?id=$appId',
    );
  }

  /// 下载链接必须带上 APIKEY，否则接口会返回 401。
  static String downloadUrlFor(Map<String, dynamic> app) {
    final raw = (app['download_url'] as String? ?? '').trim();
    final base = raw.isEmpty ? '$appDownloadApiUrl?id=$appId' : raw;
    final uri = Uri.tryParse(base);
    if (uri == null || uri.queryParameters['apikey'] != null) {
      return base;
    }
    return uri.replace(
      queryParameters: {
        ...uri.queryParameters,
        'apikey': appApiKey,
      },
    ).toString();
  }

  /// 取本次版本的更新说明；商店没写时返回空串。
  static String notesForVersion(Map<String, dynamic> app, String version) {
    final logs = app['version_logs'];
    if (logs is! List) {
      return '';
    }
    for (final item in logs) {
      if (item is! Map) {
        continue;
      }
      final log = Map<String, dynamic>.from(item);
      if (log['version'] != version) {
        continue;
      }
      final notes = (log['update_notes'] as String? ?? '').trim();
      if (notes.isNotEmpty) {
        return notes;
      }
    }
    return '';
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) {
      return null;
    }
    return DateTime.tryParse(value.trim());
  }

  static int buildNumberFromVersion(String version) {
    final parts = version.split('.').map(int.tryParse).toList();
    if (parts.length != 3 || parts.any((item) => item == null)) {
      return 0;
    }
    return parts[0]! * 1000 + parts[1]! * 100 + parts[2]!;
  }

  Future<AppUpdatePlatform?> detectCurrentPlatform() async {
    if (Platform.operatingSystem == 'ohos') {
      return AppUpdatePlatform.ohos;
    }
    if (Platform.isAndroid) {
      return AppUpdatePlatform.android;
    }
    if (Platform.isWindows) {
      return AppUpdatePlatform.windows;
    }
    if (Platform.isLinux) {
      return AppUpdatePlatform.linux;
    }
    if (Platform.isMacOS) {
      return AppUpdatePlatform.macos;
    }
    return null;
  }

  /// 商店只提供一个 HAP 安装包，取与当前平台匹配的第一个资产即可。
  Future<AppUpdateAsset?> pickRecommendedAsset(
    AppUpdateRelease release, {
    AppUpdatePlatform? platform,
  }) async {
    final currentPlatform = platform ?? await detectCurrentPlatform();
    if (currentPlatform == null) {
      return null;
    }
    for (final asset in release.assets) {
      if (asset.platform == currentPlatform) {
        return asset;
      }
    }
    return null;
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
