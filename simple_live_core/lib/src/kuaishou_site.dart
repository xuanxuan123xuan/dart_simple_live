import 'dart:async';
import 'interface/refreshable_categories.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:simple_live_core/src/common/core_cancellation.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/core_log.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/common/kuaishou_cooldown_evidence_tracker.dart';
import 'package:simple_live_core/src/common/kuaishou_cookie.dart';
import 'package:simple_live_core/src/common/kuaishou_live_link.dart';
import 'package:simple_live_core/src/common/kuaishou_request_coordinator.dart';
import 'package:simple_live_core/src/danmaku/kuaishou_danmaku.dart';
import 'package:simple_live_core/src/interface/live_danmaku.dart';
import 'package:simple_live_core/src/interface/live_room_category_resolver.dart';
import 'package:simple_live_core/src/interface/live_site.dart';
import 'package:simple_live_core/src/model/live_anchor_item.dart';
import 'package:simple_live_core/src/model/live_category.dart';
import 'package:simple_live_core/src/model/live_category_result.dart';
import 'package:simple_live_core/src/model/live_play_quality.dart';
import 'package:simple_live_core/src/model/live_play_url.dart';
import 'package:simple_live_core/src/model/live_room_detail.dart';
import 'package:simple_live_core/src/model/live_room_item.dart';
import 'package:simple_live_core/src/model/live_search_result.dart';

/// 快手返回了需要用户在网页中完成的滑块验证。
///
/// The error lives here so the HarmonyOS port can expose the recovery signal
/// without widening the shared core error file outside this task's scope.
class KuaishouVerificationRequiredError extends CoreError {
  KuaishouVerificationRequiredError({
    required this.roomId,
    this.sessionKey,
    Object? cause,
  }) : super(
          '请在快手页面完成滑块验证或安全验证后重试',
          statusCode: 403,
          kind: CoreErrorKind.http,
          cause: cause,
        );

  final String roomId;
  final String? sessionKey;

  @override
  String toString() => message;
}

/// 快手请求的来源（用于请求观测与后续协调器优先级）。
enum KuaishouRequestSource {
  /// 用户主动进房（点击房间卡片）
  userEnter,

  /// 多开格子加载：优先级接近用户进房，但仍需遵守请求间隔。
  multiRoom,

  /// 直播状态轮询 / 播放恢复
  roomStatusPolling,

  /// 播放链路内的恢复性重试
  playbackRecovery,

  /// 关注列表后台状态刷新
  followStatus,

  /// 弹幕凭证解析
  danmakuCredential,

  /// 手动解析 / 其他入口
  manual,

  /// 未标记来源
  unknown,
}

/// 快手响应错误分类（S2-T2）。
enum KuaishouErrorClassification {
  /// 无错误 / 正常响应。
  none,

  /// 403：无权限（可能是风控/挑战页）。
  forbidden,

  /// 429：请求过于频繁（明确限流）。
  rateLimited,

  /// 挑战页/验证码（页面特征识别）。
  challengePage,

  /// 其他 HTTP 错误。
  httpError,

  /// 网络层失败（连接/超时）。
  networkError,

  /// 登录 Cookie 已被明确拒绝或页面已回到登录态。
  credentialInvalid,
}

enum KuaishouAccountHealthEvent {
  rateLimited,
  securityChallenge,
  credentialInvalid,
}

class KuaishouAccountFallbackSession {
  const KuaishouAccountFallbackSession({
    required this.sessionKey,
    required this.cookie,
    required this.kww,
  });

  final String sessionKey;
  final String cookie;
  final String kww;
}

/// 用户进入快手直播间时，所有可用账号尝试结束后仍存在明确限流。
///
/// 只携带账号槽位名和冷却时间，不包含 Cookie、UID、DID 或播放地址。
class KuaishouRateLimitError extends CoreError {
  KuaishouRateLimitError({
    required this.attemptedSessionKeys,
    required this.rateLimitedSessionKeys,
    required this.cooldownUntil,
    Object? cause,
  }) : super(
          '快手请求过快，已暂停请求，请稍后重试',
          statusCode: 429,
          kind: CoreErrorKind.http,
          cause: cause,
        );

  final List<String> attemptedSessionKeys;
  final List<String> rateLimitedSessionKeys;
  final DateTime? cooldownUntil;

  @override
  String toString() => message;
}

typedef KuaishouAccountFallbackProvider = KuaishouAccountFallbackSession?
    Function(String attemptedSessionKey);
typedef KuaishouAccountFallbackAvailabilityProvider = bool Function(
  String attemptedSessionKey,
);

abstract class KuaishouCategorySnapshotStore {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> snapshot);
}

/// 以 async-local 方式携带当前快手请求来源，供站点内部日志聚合使用。
/// 不改动 LiveSite 接口签名即可让调用方标记来源；未标记时回退 unknown。
class KuaishouRequestTrace {
  KuaishouRequestTrace._();

  static const _sourceKey = #kuaishouRequestSource;
  static const _scopeKey = #kuaishouRequestScope;
  static const _forceNetworkKey = #kuaishouForceNetwork;
  static const _credentialCancellationKey = #kuaishouCredentialCancellation;
  static int _nextCredentialScope = 0;

  static Future<T> runCredentialRequest<T>(
    CoreCancellation cancellation,
    Future<T> Function() action,
  ) {
    final scope = 'kuaishou:danmaku:${++_nextCredentialScope}';
    return runZoned(action, zoneValues: {
      _scopeKey: scope,
      _credentialCancellationKey: cancellation,
    });
  }

  static CoreCancellation? get _credentialCancellation =>
      Zone.current[_credentialCancellationKey] as CoreCancellation?;

  // A cancellable request owns its physical work. A later start, even for
  // the same room, cannot merge into an attempt being canceled.
  static String _credentialRequestKey(String key) =>
      _credentialCancellation == null ? key : '$key:$scopeId';

  static void _ensureCredentialRequestActive() {
    if (_credentialCancellation?.isCancelled ?? false) {
      throw KuaishouRequestCanceledError('快手弹幕凭证请求已取消');
    }
  }

  static KuaishouRequestSource get current =>
      Zone.current[_sourceKey] as KuaishouRequestSource? ??
      KuaishouRequestSource.unknown;

  static String? get scopeId => Zone.current[_scopeKey] as String?;

  static bool get forceNetwork =>
      Zone.current[_forceNetworkKey] as bool? ?? false;

  static Future<T> run<T>(
    KuaishouRequestSource source,
    Future<T> Function() action, {
    String? scopeId,
    bool forceNetwork = false,
  }) {
    return Zone.current.fork(zoneValues: {
      _sourceKey: source,
      if (scopeId != null) _scopeKey: scopeId,
      _forceNetworkKey: forceNetwork,
    }).run(action);
  }
}

class KuaishouSite extends LiveSite
    implements LiveRoomCategoryResolver, RefreshableCategories {
  static const int _liveSearchPageSize = 20;
  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
  KuaishouSite({
    Dio? anonymousDio,
    Dio Function()? authenticatedDioFactory,
    CookieJar Function()? cookieJarFactory,
    KuaishouRequestCoordinator? coordinator,
    KuaishouRequestCoordinator? searchCoordinator,
    KuaishouCategorySnapshotStore? categorySnapshotStore,
    DateTime Function()? nowProvider,
  })  : _anonymousDio = anonymousDio ?? Dio(),
        _authenticatedDioFactory = authenticatedDioFactory ?? Dio.new,
        _cookieJarFactory = cookieJarFactory ?? CookieJar.new,
        _categorySnapshotStore = categorySnapshotStore,
        _now = nowProvider ?? DateTime.now,
        coordinator = coordinator ?? KuaishouRequestCoordinator(),
        searchCoordinator = searchCoordinator ?? KuaishouRequestCoordinator() {
    id = "kuaishou";
    name = "快手直播";
  }

  static const String _legacySessionKey = 'legacy';
  final Map<String, _KuaishouAccountTransport> _accountTransports = {};
  String _activeAccountSessionKey = _legacySessionKey;
  bool _anonymousMode = false;

  _KuaishouAccountTransport get _activeTransport =>
      _transportFor(_activeAccountSessionKey);

  String get activeAccountSessionKey => _activeAccountSessionKey;
  bool get anonymousMode => _anonymousMode;

  /// Legacy accessors remain available for existing callers and tests. Values
  /// are routed to the currently active account transport.
  String get customCookie => _activeTransport.customCookie;
  set customCookie(String value) => _activeTransport.customCookie = value;

  String get customKww => _activeTransport.customKww;
  set customKww(String value) => _activeTransport.customKww = value;

  String get cookie => _activeTransport.cookie;
  set cookie(String value) => _activeTransport.cookie = value;

  Map<String, String> get cookieObj => _activeTransport.cookieObj;
  set cookieObj(Map<String, String> value) =>
      _activeTransport.cookieObj = value;

  /// 当前进程内正在执行中的快手详情请求数（观测用）。
  int activeDetailRequests = 0;

  /// 最近一次快手响应分类，供当前请求选择备用账号和错误展示使用。
  KuaishouErrorClassification get lastErrorClassification =>
      _activeTransport.lastErrorClassification;

  void Function(KuaishouAccountHealthEvent event)? onAccountHealthEvent;
  void Function(String sessionKey, KuaishouAccountHealthEvent event)?
      onAccountSessionHealthEvent;

  /// Supplies the other available account for one foreground room operation.
  /// The provider does not change the globally selected account.
  KuaishouAccountFallbackProvider? accountFallbackProvider;

  /// Side-effect-free fallback availability check. The provider itself may
  /// return null, so its mere presence must never suppress host cooldown.
  KuaishouAccountFallbackAvailabilityProvider?
      accountFallbackAvailabilityProvider;

  /// 快手敏感请求的进程级协调器：全局最小间隔、优先级、同房合并与短缓存。
  final KuaishouRequestCoordinator coordinator;

  /// 匿名通道使用独立 Dio，永不安装 CookieManager，也不读取登录 CookieJar。
  final Dio _anonymousDio;

  /// 用户主动搜索使用独立的公开 API 单通道。
  ///
  /// 搜索仍然串行、合并且有硬超时，但不会排在房间详情、关注刷新等长任务
  /// 后面，避免聚合搜索的总时间预算在请求真正发出前就耗尽。
  final KuaishouRequestCoordinator searchCoordinator;

  final Dio Function() _authenticatedDioFactory;
  final CookieJar Function() _cookieJarFactory;
  final KuaishouCategorySnapshotStore? _categorySnapshotStore;
  final DateTime Function() _now;
  // 目录与进房只共享展示字段，播放地址和弹幕凭证不进入关注缓存。
  final _followPreviews = <String, _KuaishouRoomSnapshot>{};
  final Map<String, _KuaishouRoomSnapshot> _anonymousRoomSnapshots = {};
  final StreamController<List<LiveCategory>> _categoryUpdates =
      StreamController<List<LiveCategory>>.broadcast();
  Future<List<LiveCategory>>? _categoryRefreshInFlight;
  @override
  Stream<List<LiveCategory>> get categoryUpdates => _categoryUpdates.stream;

  void cancelScope(String scopeId) {
    coordinator.cancelScope(scopeId);
    searchCoordinator.cancelScope(scopeId);
  }

  /// 房间详情成功缓存 TTL（短窗口复用，播放地址有效期未核实前取保守值）。
  static const Duration _detailCacheTtl = Duration(seconds: 15);

  /// Public catalog playback URLs are signed and can expire quickly. Keep only
  /// a brief in-memory snapshot so opening a card can reuse the exact payload
  /// that made the card visible without treating it as durable room metadata.
  static const Duration _anonymousRoomSnapshotTtl = Duration(seconds: 60);
  static const int _anonymousRoomSnapshotCapacity = 256;

  /// 403/挑战页的连续凭据拒绝证据，按端点与 Cookie 会话隔离。
  _KuaishouAccountTransport _transportFor(String sessionKey) {
    return _accountTransports.putIfAbsent(
      sessionKey,
      () => _KuaishouAccountTransport(sessionKey),
    );
  }

  /// Selects one account slot while retaining every other slot's independent
  /// CookieJar, Dio, parsed-cookie state, DID state, and cache namespace.
  void activateAccountSession({
    required String sessionKey,
    required String cookie,
    required String kww,
  }) {
    final transport = _transportFor(sessionKey);
    final credentialCookie = sanitizeKuaishouCredentialCookie(cookie);
    if (transport.customCookie != credentialCookie ||
        transport.customKww != kww) {
      transport.resetCredential(cookie: credentialCookie, kww: kww);
    }
    transport.hardBlocked = false;
    transport.cooldownUntil = null;
    transport.lastHealthEvent = null;
    _activeAccountSessionKey = sessionKey;
    _anonymousMode = false;
  }

  /// Applies the full Cookie observed after an in-app verification page.
  ///
  /// Portable credentials intentionally omit device-scoped fields. Keep those
  /// fields in the active transport only so the just-verified browser session
  /// can be reused without persisting them as account credentials.
  void restoreVerifiedAccountSession({
    required String sessionKey,
    required String cookie,
    required String kww,
  }) {
    final transport = _transportFor(sessionKey);
    final credentialCookie = sanitizeKuaishouCredentialCookie(cookie);
    if (transport.customCookie != credentialCookie ||
        transport.customKww != kww) {
      transport.resetCredential(cookie: credentialCookie, kww: kww);
    }
    final values = _parseCookieHeader(cookie);
    transport.cookieObj = values;
    transport.cookie = _formatCookieHeader(values);
    transport.hardBlocked = false;
    transport.cooldownUntil = null;
    transport.lastHealthEvent = null;
    _activeAccountSessionKey = sessionKey;
    _anonymousMode = false;
  }

  void activateAnonymousMode() {
    _activeAccountSessionKey = _legacySessionKey;
    _anonymousMode = true;
  }

  /// Test-only observability without exposing cookie values.
  Object? authenticatedDioIdentityFor(String sessionKey) =>
      _accountTransports[sessionKey]?.sessionDio;

  Object? cookieJarIdentityFor(String sessionKey) =>
      _accountTransports[sessionKey]?.sessionCookieJar;

  bool didReportAttemptedFor(String sessionKey) =>
      _accountTransports[sessionKey]?.didReportAttempted ?? false;

  /// 确保长期会话已初始化；customCookie 通过请求头随请求传入。
  void _ensureSession(_KuaishouAccountTransport transport) {
    if (transport.sessionDio != null) {
      return;
    }
    final dio = _authenticatedDioFactory();
    dio.options.connectTimeout = const Duration(seconds: 5);
    dio.options.sendTimeout = const Duration(seconds: 5);
    dio.options.receiveTimeout = const Duration(seconds: 5);
    final cookieJar = _cookieJarFactory();
    dio.interceptors.add(CookieManager(cookieJar));
    transport.sessionDio = dio;
    transport.sessionCookieJar = cookieJar;
  }

  /// 账号切换 / 自定义 Cookie 变化时显式清空会话并重建，
  /// 避免旧账号 Cookie 污染新账号（冷启动方案 11 风险登记）。
  void resetCookieSession() {
    _activeTransport.resetCredential(
      cookie: sanitizeKuaishouCredentialCookie(
        _activeTransport.customCookie,
      ),
      kww: _activeTransport.customKww,
    );
  }

  /// Rebuild one account's device-scoped web session while preserving its
  /// configured authentication credential. Global cooldown is intentionally
  /// retained, so this cannot be used to bypass a rate-limit window.
  bool resetAccountDeviceSession(String sessionKey) {
    final transport = _accountTransports[sessionKey];
    if (transport == null || transport.customCookie.trim().isEmpty) {
      return false;
    }
    transport.resetCredential(
      cookie: sanitizeKuaishouCredentialCookie(transport.customCookie),
      kww: transport.customKww,
    );
    CoreLog.i('[ks-session] rebuilt account_slot=$sessionKey');
    return true;
  }

  static const List<String> _imageExtensions = [
    'svgz',
    'pjp',
    'png',
    'ico',
    'avif',
    'tiff',
    'tif',
    'jfif',
    'svg',
    'xbm',
    'pjpeg',
    'webp',
    'jpg',
    'jpeg',
    'bmp',
    'gif',
  ];

  Map<String, dynamic> get _headers => {
        'User-Agent': userAgent,
        'accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.9',
        'connection': 'keep-alive',
        'sec-ch-ua': 'Google Chrome;v=120, Chromium;v=120, Not=A?Brand;v=24',
        'sec-ch-ua-platform': 'Windows',
        'Sec-Fetch-Dest': 'document',
        'Sec-Fetch-Mode': 'navigate',
        'Sec-Fetch-Site': 'same-origin',
        'Sec-Fetch-User': '?1',
      };

  Map<String, dynamic> _searchHeaders(String keyword) => {
        ..._headers,
        'accept': 'application/json, text/plain, */*',
        'referer':
            'https://live.kuaishou.com/search?keyword=${Uri.encodeComponent(keyword)}',
        'Sec-Fetch-Dest': 'empty',
        'Sec-Fetch-Mode': 'cors',
      };

  Future<_KuaishouPublicJsonResponse> _getPublicJson(
    String url, {
    Map<String, dynamic>? queryParameters,
    required Map<String, dynamic> headers,
    CoreCancellation? cancellation,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final transport = _anonymousMode ? null : _preferredCookieTransport();
    if (transport == null) {
      return _getAnonymousPublicJson(
        url,
        queryParameters: queryParameters,
        headers: headers,
        cancellation: cancellation,
        timeout: timeout,
      );
    }
    Future<_KuaishouPublicJsonResponse> requestWith(
      _KuaishouAccountTransport selected,
    ) async {
      final requestHeaders = <String, dynamic>{...headers};
      final cookieHeader = _currentCookieHeaderFor(selected).trim();
      if (cookieHeader.isEmpty) {
        throw CoreError(
          '请先配置快手账号 Cookie',
          statusCode: 401,
          kind: CoreErrorKind.http,
        );
      }
      requestHeaders['cookie'] = cookieHeader;
      final result = await HttpClient.instance.getJson(
        url,
        queryParameters: queryParameters,
        header: requestHeaders,
        cancellation: cancellation,
        timeout: timeout,
      );
      _throwIfExplicitRateLimit(result);
      return _KuaishouPublicJsonResponse(result, isAnonymous: false);
    }

    try {
      return await requestWith(transport);
    } catch (firstError, firstStackTrace) {
      final fallback = _preferredCookieTransport(excluding: transport);
      if (fallback != null) {
        return requestWith(fallback);
      }
      Error.throwWithStackTrace(firstError, firstStackTrace);
    }
  }

  Future<_KuaishouPublicJsonResponse> _getAnonymousPublicJson(
    String url, {
    Map<String, dynamic>? queryParameters,
    required Map<String, dynamic> headers,
    CoreCancellation? cancellation,
    required Duration timeout,
  }) async {
    if (cancellation?.isCancelled == true) {
      throw CoreCancelledError();
    }
    final cancelToken = cancellation == null ? null : CancelToken();
    void cancelRequest() => cancelToken?.cancel();
    cancellation?.addListener(cancelRequest);
    final anonymousHeaders = <String, dynamic>{...headers}
      ..removeWhere((key, _) => key.toLowerCase() == 'cookie');
    try {
      final response = await _anonymousDio.get<dynamic>(
        url,
        queryParameters: queryParameters,
        options: Options(
          headers: anonymousHeaders,
          responseType: ResponseType.json,
          connectTimeout: timeout,
          sendTimeout: timeout,
          receiveTimeout: timeout,
        ),
        cancelToken: cancelToken,
      );
      final result = response.data;
      _throwIfExplicitRateLimit(result);
      return _KuaishouPublicJsonResponse(result, isAnonymous: true);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel &&
          cancellation?.isCancelled == true) {
        throw CoreCancelledError(cause: error);
      }
      if (error.type == DioExceptionType.badResponse) {
        throw CoreError(
          error.message ?? '快手公开接口请求失败',
          statusCode: error.response?.statusCode ?? 0,
          kind: CoreErrorKind.http,
          cause: error,
        );
      }
      throw CoreError(
        '快手公开接口请求失败',
        kind: CoreErrorKind.network,
        cause: error,
      );
    } finally {
      cancellation?.removeListener(cancelRequest);
    }
  }

  _KuaishouAccountTransport? _preferredCookieTransport({
    _KuaishouAccountTransport? excluding,
  }) {
    final active = _activeTransport;
    if (!identical(active, excluding) &&
        _currentCookieHeaderFor(active).trim().isNotEmpty) {
      return active;
    }
    return _resolveFallbackTransport(excluding ?? active);
  }

  Map<String, dynamic> _headersWithCookieFor(
    _KuaishouAccountTransport transport,
  ) {
    final headers = <String, dynamic>{..._headers};
    final cookieValue = _currentCookieHeaderFor(transport);
    if (cookieValue.isNotEmpty) {
      headers['cookie'] = cookieValue;
    }
    return headers;
  }

  static String resolveServerKww(String cookie, String fallback) {
    for (final part in cookie.split(';')) {
      final item = part.trim();
      if (!item.startsWith('kwfv1=')) {
        continue;
      }
      final value = item.substring('kwfv1='.length).trim();
      if (value.isEmpty) {
        continue;
      }
      try {
        return '${Uri.decodeComponent(value)}###ssrc';
      } catch (_) {
        return '$value###ssrc';
      }
    }
    return fallback.trim();
  }

  static String resolveRoomTitle(Map room) => _roomTitle(room).title;

  static ({String title, bool fallback}) _roomTitle(Map room) {
    final liveStream =
        room["liveStream"] is Map ? room["liveStream"] as Map : const {};
    final title = _firstNonEmpty([
      room["caption"],
      room["title"],
      liveStream["caption"],
      liveStream["title"],
    ]);
    if (title.isNotEmpty) return (title: title, fallback: false);
    final gameInfo =
        room["gameInfo"] is Map ? room["gameInfo"] as Map : const {};
    final author = room["author"] is Map ? room["author"] as Map : const {};
    return (
      title: _firstNonEmpty([gameInfo["name"], author["name"]]),
      fallback: true
    );
  }

  static LiveStatusState resolveLiveState(Map room) {
    final liveStream = _resolveLiveStream(room);
    final liveStreamId = liveStream["id"]?.toString().trim() ?? '';
    final playableUrls = extractPlayableUrls(
      liveStream["playUrls"] ?? room["playUrls"],
    );
    if (liveStreamId.isNotEmpty ||
        playableUrls.isNotEmpty ||
        _isLiveFlag(room["isLiving"]) ||
        _isLiveFlag(room["living"]) ||
        _isLiveFlag(liveStream["isLiving"]) ||
        _isLiveFlag(liveStream["living"])) {
      return LiveStatusState.live;
    }
    // Kuaishou sometimes returns an HTTP 200 room page whose payload is an
    // error snapshot (for example errorType=2 / "请求过快，请稍后重试").
    // Such snapshots also carry isLiving=false, but that is not evidence that
    // the broadcaster went offline.
    if (_hasRoomError(room)) {
      return LiveStatusState.unknown;
    }
    if (_isOfflineFlag(room["isLiving"]) ||
        _isOfflineFlag(room["living"]) ||
        _isOfflineFlag(liveStream["isLiving"]) ||
        _isOfflineFlag(liveStream["living"])) {
      return LiveStatusState.offline;
    }
    return LiveStatusState.unknown;
  }

  static bool _hasRoomError(Map room) {
    final error = room["errorType"];
    if (error is Map) {
      if (error.isEmpty) return false;
      final type = error["type"];
      final normalizedType = type?.toString().trim() ?? '';
      if (normalizedType.isNotEmpty && normalizedType != '0') {
        return true;
      }
      for (final key in const ["title", "content", "url"]) {
        if (error[key]?.toString().trim().isNotEmpty == true) {
          return true;
        }
      }
      return false;
    }
    return error?.toString().trim().isNotEmpty == true;
  }

  static LiveStatusState resolvePlayListState(dynamic playList) {
    if (playList is! List || playList.isEmpty) {
      return LiveStatusState.unknown;
    }
    final states =
        playList.whereType<Map>().map(resolveLiveState).toList(growable: false);
    if (states.any((state) => state == LiveStatusState.live)) {
      return LiveStatusState.live;
    }
    if (states.isNotEmpty &&
        states.every((state) => state == LiveStatusState.offline)) {
      return LiveStatusState.offline;
    }
    return LiveStatusState.unknown;
  }

  static Map? selectLiveRoomFromPlayList(
    Iterable<dynamic> playList,
    String roomId,
  ) {
    final rooms = playList.whereType<Map>().toList(growable: false);
    if (rooms.isEmpty) {
      return null;
    }

    final targetRoomId = roomId.trim();
    final matchingRooms = targetRoomId.isEmpty
        ? rooms
        : rooms
            .where((room) => _matchesRoomId(room, targetRoomId))
            .toList(growable: false);
    final candidates = matchingRooms.isEmpty ? rooms : matchingRooms;
    return candidates.firstWhere(
      resolveLiveStatus,
      orElse: () => candidates.first,
    );
  }

  static bool resolveLiveStatus(Map room) =>
      resolveLiveState(room) == LiveStatusState.live;

  static Map _resolveLiveStream(Map room) {
    final nested = room["liveStream"];
    if (nested is Map && nested.isNotEmpty) {
      return nested;
    }
    return room;
  }

  static bool _matchesRoomId(Map room, String roomId) {
    final author = room["author"] is Map ? room["author"] as Map : const {};
    return author["id"]?.toString().trim() == roomId ||
        room["authorId"]?.toString().trim() == roomId ||
        room["userId"]?.toString().trim() == roomId;
  }

  static bool _isLiveFlag(dynamic value) {
    return value == true ||
        value == 1 ||
        value?.toString().toLowerCase() == "true";
  }

  static bool _isOfflineFlag(dynamic value) {
    return value == false ||
        value == 0 ||
        value?.toString().toLowerCase() == "false";
  }

  static List<String> extractPlayableUrls(dynamic value) {
    final urls = <String>[];
    final seen = <String>{};

    void collect(dynamic current) {
      if (current is String) {
        final url = current.trim();
        final uri = Uri.tryParse(url);
        final scheme = uri?.scheme.toLowerCase();
        if (url.isNotEmpty &&
            (scheme == 'http' || scheme == 'https' || scheme == 'rtmp') &&
            seen.add(url)) {
          urls.add(url);
        }
        return;
      }
      if (current is Map) {
        for (final child in current.values) {
          collect(child);
        }
        return;
      }
      if (current is Iterable) {
        for (final child in current) {
          collect(child);
        }
      }
    }

    collect(value);
    return urls;
  }

  void _rememberCatalogRoom(
    Map room, {
    required bool fromAnonymousResponse,
  }) {
    final liveStream = _resolveLiveStream(room);
    final playUrls = liveStream["playUrls"] ?? room["playUrls"];

    final author = room["author"] is Map ? room["author"] as Map : const {};
    final roomId = _firstNonEmpty([
      author["id"],
      room["authorId"],
      room["userId"],
    ]);
    if (roomId.isEmpty) return;

    final gameInfo =
        room["gameInfo"] is Map ? room["gameInfo"] as Map : const {};
    var cover = liveStream["poster"]?.toString() ??
        room["poster"]?.toString() ??
        gameInfo["poster"]?.toString() ??
        '';
    if (cover.isNotEmpty && !isImageUrl(cover)) {
      cover = '$cover.jpg';
    }
    final liveState = resolveLiveState(room);
    final title = _roomTitle(room);
    final detail = LiveRoomDetail(
      roomId: roomId,
      title: title.title,
      titleIsFallback: title.fallback,
      cover: cover,
      userName:
          author["name"]?.toString() ?? room["userName"]?.toString() ?? '',
      userAvatar: author["avatar"]?.toString() ?? '',
      online: resolveRoomOnline(room),
      introduction: author["description"]?.toString(),
      notice: author["description"]?.toString(),
      status: liveState == LiveStatusState.live,
      liveStatusState: liveState,
      url: KuaishouLiveLink.publicRoomUrl(roomId),
      data: playUrls,
      // Public list responses do not provide durable websocket credentials.
      // Keeping this null also prevents account-only danmaku retries.
      danmakuData: null,
      categoryId: gameInfo["id"]?.toString(),
      categoryName: gameInfo["name"]?.toString(),
    );
    _rememberFollowPreview(detail);
    if (fromAnonymousResponse && extractPlayableUrls(playUrls).isNotEmpty) {
      _storeAnonymousRoomSnapshot(roomId, detail);
    }
  }

  /// 按现有 TTL / 容量 / 去重规则写入一条游客房间快照。
  void _storeAnonymousRoomSnapshot(String roomId, LiveRoomDetail detail) {
    final now = _now();
    _anonymousRoomSnapshots.removeWhere(
      (_, snapshot) => !snapshot.expiresAt.isAfter(now),
    );
    if (!_anonymousRoomSnapshots.containsKey(roomId) &&
        _anonymousRoomSnapshots.length >= _anonymousRoomSnapshotCapacity) {
      final oldest = _anonymousRoomSnapshots.entries.reduce(
        (left, right) =>
            left.value.expiresAt.isBefore(right.value.expiresAt) ? left : right,
      );
      _anonymousRoomSnapshots.remove(oldest.key);
    }
    _anonymousRoomSnapshots[roomId] = _KuaishouRoomSnapshot(
      detail,
      now.add(_anonymousRoomSnapshotTtl),
    );
  }

  /// 把匿名房间页（状态或播放意图）解析出的 live 详情回填为游客快照。
  ///
  /// 关注刷新等状态请求解析出的详情若带可播放 URL，此前会被直接丢弃；
  /// 回填后随后的进房可以直接复用这份游客播放地址。只有 live 且带
  /// 可播放 URL 的详情才会写入；roomId 为空则跳过。
  void _rememberAnonymousDetailSnapshot(LiveRoomDetail detail) {
    if (detail.resolvedLiveStatus != LiveStatusState.live) return;
    if (extractPlayableUrls(detail.data).isEmpty) return;
    final roomId = detail.roomId.trim();
    if (roomId.isEmpty) return;
    _storeAnonymousRoomSnapshot(roomId, _anonymousSnapshotDetailOf(detail));
  }

  /// 快照保存无弹幕凭证版本：页面凭证随原始详情返回给调用方，快照仅
  /// 承载房间元数据与游客播放地址（与列表快照语义一致）。
  static LiveRoomDetail _anonymousSnapshotDetailOf(LiveRoomDetail detail) {
    return LiveRoomDetail(
      roomId: detail.roomId,
      title: detail.title,
      titleIsFallback: detail.titleIsFallback,
      cover: detail.cover,
      userName: detail.userName,
      userAvatar: detail.userAvatar,
      online: detail.online,
      introduction: detail.introduction,
      notice: detail.notice,
      status: detail.status,
      liveStatusState: detail.liveStatusState,
      data: detail.data,
      danmakuData: null,
      url: detail.url,
      isRecord: detail.isRecord,
      showTime: detail.showTime,
      categoryId: detail.categoryId,
      categoryName: detail.categoryName,
      categoryParentId: detail.categoryParentId,
      categoryParentName: detail.categoryParentName,
      categoryPic: detail.categoryPic,
    );
  }

  LiveRoomDetail? _readAnonymousRoomSnapshot(String roomId) {
    final normalizedRoomId = roomId.trim();
    final snapshot = _anonymousRoomSnapshots[normalizedRoomId];
    if (snapshot == null) return null;
    if (!snapshot.expiresAt.isAfter(_now())) {
      _anonymousRoomSnapshots.remove(normalizedRoomId);
      return null;
    }
    return snapshot.detail;
  }

  static String _firstNonEmpty(Iterable<dynamic> values) {
    for (final value in values) {
      final text = value?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  @override
  LiveDanmaku getDanmaku() => _anonymousMode
      ? LiveDanmaku()
      : KuaishouDanmaku(
          credentialCooldownCheck: () =>
              coordinator.isCredentialRecoveryPaused ||
              _activeTransport.hardBlocked ||
              (_activeTransport.cooldownUntil?.isAfter(DateTime.now()) ??
                  false),
        );

  // ==================== 分类 ====================

  static const int _categorySnapshotVersion = 1;
  static const Duration _categorySnapshotTtl = Duration(hours: 12);
  static const String _categoryRefreshScope = 'kuaishou:category-refresh';

  List<LiveCategory> _emptyCategoryRoots() => <LiveCategory>[
        LiveCategory(id: "1", name: "热门", children: []),
        LiveCategory(id: "2", name: "网游", children: []),
        LiveCategory(id: "3", name: "单机", children: []),
        LiveCategory(id: "4", name: "手游", children: []),
        LiveCategory(id: "5", name: "棋牌", children: []),
        LiveCategory(id: "6", name: "娱乐", children: []),
        LiveCategory(id: "7", name: "综合", children: []),
        LiveCategory(id: "8", name: "文化", children: []),
      ];

  @override
  Future<List<LiveCategory>> getCategores() async {
    final cached = await _readCategorySnapshot();
    if (cached != null) {
      if (_now().difference(cached.savedAt) > _categorySnapshotTtl) {
        unawaited(refreshCategories().catchError((Object error) {
          CoreLog.i('[ks-category] background refresh failed: $error');
          return cached.categories;
        }));
      }
      return cached.categories;
    }
    return refreshCategories();
  }

  @override
  Future<List<LiveCategory>> refreshCategories() async {
    final pending = _categoryRefreshInFlight;
    if (pending != null) return pending;

    late final Future<List<LiveCategory>> refresh;
    refresh = _refreshCategories().whenComplete(() {
      if (identical(_categoryRefreshInFlight, refresh)) {
        _categoryRefreshInFlight = null;
      }
    });
    _categoryRefreshInFlight = refresh;
    return refresh;
  }

  Future<List<LiveCategory>> _refreshCategories() async {
    final categories = _emptyCategoryRoots();
    for (final category in categories) {
      category.children.addAll(await _getAllSubCategories(category));
    }
    if (categories.length != 8 ||
        categories.any((category) => category.children.isEmpty)) {
      throw CoreError(
        '快手分区目录不完整，已保留旧缓存',
        kind: CoreErrorKind.response,
      );
    }
    final store = _categorySnapshotStore;
    if (store != null) {
      await store.write({
        'version': _categorySnapshotVersion,
        'savedAt': _now().toUtc().toIso8601String(),
        'categories': categories.map((item) => item.toJson()).toList(),
      });
    }
    _categoryUpdates.add(categories);
    return categories;
  }

  @override
  Future<LiveSubCategory?> resolveRoomCategory(LiveRoomDetail detail) async {
    final categoryId = detail.categoryId?.trim();
    if (categoryId == null || categoryId.isEmpty) return null;

    late final List<LiveCategory> categories;
    try {
      categories = await getCategores();
    } on CoreError {
      rethrow;
    } catch (error) {
      throw CoreError(
        '快手分区目录获取失败',
        kind: CoreErrorKind.network,
        cause: error,
      );
    }

    final candidatesByParent = <String, List<LiveSubCategory>>{};
    for (final root in categories) {
      final parentId = int.tryParse(root.id);
      if (parentId == null || parentId < 1 || parentId > 8) continue;
      for (final subcategory in root.children) {
        if (subcategory.id != categoryId) continue;
        final candidate = subcategory.parentId == root.id
            ? subcategory
            : LiveSubCategory(
                id: subcategory.id,
                name: subcategory.name,
                parentId: root.id,
                pic: subcategory.pic,
                children: subcategory.children,
              );
        candidatesByParent.putIfAbsent(root.id, () => []).add(candidate);
      }
    }
    if (candidatesByParent.isEmpty) return null;

    final formalParents = candidatesByParent.keys
        .where((parentId) => parentId != '1')
        .toList(growable: false);
    if (formalParents.length == 1) {
      return candidatesByParent[formalParents.single]!.first;
    }

    if (formalParents.length > 1) {
      final reportedParentId = detail.categoryParentId?.trim();
      if (reportedParentId != null &&
          formalParents.contains(reportedParentId)) {
        return candidatesByParent[reportedParentId]!.first;
      }
      return null;
    }

    return candidatesByParent['1']?.first;
  }

  Future<_KuaishouCategorySnapshot?> _readCategorySnapshot() async {
    final raw = await _categorySnapshotStore?.read();
    if (raw == null || raw['version'] != _categorySnapshotVersion) {
      return null;
    }
    try {
      final savedAt = DateTime.parse(raw['savedAt'].toString()).toLocal();
      final list = raw['categories'];
      if (list is! List || list.length != 8) return null;
      final categories = list
          .map((item) => LiveCategory.fromJson(
                Map<String, dynamic>.from(item as Map),
              ))
          .toList(growable: false);
      if (categories.any((category) => category.children.isEmpty)) return null;
      return _KuaishouCategorySnapshot(savedAt, categories);
    } catch (error) {
      CoreLog.i('[ks-category] invalid snapshot: $error');
      return null;
    }
  }

  Future<List<LiveSubCategory>> _getAllSubCategories(
    LiveCategory category,
  ) async {
    final allSubs = <LiveSubCategory>[];
    final seen = <String>{};
    for (var page = 1; page <= 10; page++) {
      final result = await _getSubCategories(category, page, 50);
      for (final sub in result.items) {
        if (seen.add('${sub.parentId}:${sub.id}')) {
          allSubs.add(sub);
        }
      }
      if (!result.hasMore) break;
      if (page == 10) {
        throw CoreError(
          '快手分区目录超过分页上限',
          kind: CoreErrorKind.response,
        );
      }
    }
    return allSubs;
  }

  Future<_KuaishouSubCategoryPage> _getSubCategories(
    LiveCategory category,
    int page,
    int pageSize,
  ) async {
    final publicResponse =
        await coordinator.schedule<_KuaishouPublicJsonResponse>(
      priority: KuaishouRequestPriority.catalogBackground,
      key: 'http:category:${category.id}:$page:$pageSize',
      traffic: KuaishouRequestTraffic.publicApi,
      scopeId: _categoryRefreshScope,
      timeout: const Duration(seconds: 8),
      task: () => _getPublicJson(
        "https://live.kuaishou.com/live_api/category/data",
        queryParameters: {"type": category.id, "page": page, "size": pageSize},
        headers: _headers,
      ),
    );
    final result = publicResponse.data;
    _throwIfExplicitRateLimit(result);
    if (result is! Map || result['data'] is! Map) {
      throw CoreError('快手分区目录响应格式错误', kind: CoreErrorKind.response);
    }
    final data = result['data'] as Map;
    final list = data['list'];
    if (list is! List || _parseResponseBoolean(data['hasMore']) == null) {
      throw CoreError('快手分区目录分页字段缺失', kind: CoreErrorKind.response);
    }
    final subs = <LiveSubCategory>[];
    for (final item in list) {
      if (item is! Map || item['id'] == null || item['name'] == null) {
        throw CoreError('快手分区目录条目格式错误', kind: CoreErrorKind.response);
      }
      subs.add(
        LiveSubCategory(
          id: item["id"].toString(),
          name: item["name"] ?? "",
          parentId: category.id,
          pic: item["poster"],
        ),
      );
    }
    return _KuaishouSubCategoryPage(
      items: subs,
      hasMore: _parseResponseBoolean(data['hasMore'])!,
    );
  }

  // ==================== 分类直播间列表 ====================

  @override
  Future<LiveCategoryResult> getCategoryRooms(
    LiveSubCategory category, {
    int page = 1,
  }) async {
    final parentId = int.tryParse(category.parentId) ?? 0;
    if (parentId < 1 || parentId > 8) {
      throw CoreError(
        '快手分区父级编号无效',
        kind: CoreErrorKind.response,
      );
    }
    final api = parentId >= 1 && parentId <= 5
        ? "https://live.kuaishou.com/live_api/gameboard/list"
        : "https://live.kuaishou.com/live_api/non-gameboard/list";

    final publicResponse =
        await coordinator.schedule<_KuaishouPublicJsonResponse>(
      priority: KuaishouRequestPriority.interactivePublic,
      key: 'http:category_rooms:$parentId:${category.id}:$page',
      traffic: KuaishouRequestTraffic.publicApi,
      scopeId: KuaishouRequestTrace.scopeId,
      timeout: const Duration(seconds: 8),
      task: () => _getPublicJson(
        api,
        queryParameters: {
          "filterType": 0,
          "pageSize": 20,
          "gameId": category.id,
          "page": page,
        },
        headers: _headers,
      ),
    );
    final result = publicResponse.data;
    _throwIfExplicitRateLimit(result);
    if (result is! Map || result['data'] is! Map) {
      throw CoreError('快手分区直播间响应格式错误', kind: CoreErrorKind.response);
    }
    final data = result['data'] as Map;
    final list = data['list'];
    final hasMore = _parseResponseBoolean(data['hasMore']);
    if (list is! List || hasMore == null) {
      throw CoreError('快手分区直播间分页字段缺失', kind: CoreErrorKind.response);
    }
    var items = <LiveRoomItem>[];
    for (var item in list) {
      if (item is! Map) continue;
      _rememberCatalogRoom(
        item,
        fromAnonymousResponse: publicResponse.isAnonymous,
      );
      var cover = item['poster']?.toString() ?? '';
      if (cover.isNotEmpty && !isImageUrl(cover)) {
        cover = '$cover.jpg';
      }
      items.add(
        LiveRoomItem(
          roomId: item["author"]["id"]?.toString() ?? '',
          title: item['caption']?.toString() ?? '',
          cover: cover,
          userName: item["author"]["name"]?.toString() ?? '',
          online: _parseInt(item["watchingCount"]),
        ),
      );
    }

    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  // ==================== 推荐直播间 ====================

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    final publicResponse =
        await coordinator.schedule<_KuaishouPublicJsonResponse>(
      priority: KuaishouRequestPriority.interactivePublic,
      key: 'http:home:$page',
      traffic: KuaishouRequestTraffic.publicApi,
      scopeId: KuaishouRequestTrace.scopeId,
      timeout: const Duration(seconds: 8),
      task: () => _getPublicJson(
        "https://live.kuaishou.com/live_api/home/list",
        headers: _headers,
      ),
    );
    final result = publicResponse.data;
    _throwIfExplicitRateLimit(result);
    if (result is! Map || result['data'] is! Map) {
      throw CoreError('快手推荐响应格式错误', kind: CoreErrorKind.response);
    }
    final list = (result['data'] as Map)['list'];
    if (list is! List) {
      throw CoreError('快手推荐列表字段缺失', kind: CoreErrorKind.response);
    }
    var items = <LiveRoomItem>[];

    for (var item in list) {
      if (item is! Map) continue;
      for (var sitem in item["gameLiveInfo"] ?? []) {
        if (sitem is! Map) continue;
        for (var titem in sitem["liveInfo"] ?? []) {
          if (titem is! Map) continue;
          _rememberCatalogRoom(
            titem,
            fromAnonymousResponse: publicResponse.isAnonymous,
          );
          var author = titem["author"];
          var gameInfo = titem["gameInfo"];
          var cover = gameInfo['poster']?.toString() ?? '';
          items.add(
            LiveRoomItem(
              roomId: author["id"]?.toString() ?? '',
              title: resolveRoomTitle(titem),
              cover: cover,
              userName: author["name"]?.toString() ?? '',
              online: _parseInt(titem["watchingCount"]),
            ),
          );
        }
      }
    }
    if (items.any((item) => item.online > 0)) {
      items.sort((a, b) => b.online.compareTo(a.online));
    }

    return LiveCategoryResult(hasMore: false, items: items);
  }

  // ==================== 搜索 ====================

  @override
  Future<LiveSearchRoomResult> searchRooms(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    Object? primaryError;
    try {
      final result = await _searchLiveStreams(
        keyword,
        page: page,
        cancellation: cancellation,
      );
      return result;
    } on CoreCancelledError {
      rethrow;
    } catch (error) {
      primaryError = error;
    }

    if (page > 1) {
      throw _searchFailure('直播间', primaryError);
    }

    try {
      return await _searchRoomsByOverview(
        keyword,
        cancellation: cancellation,
      );
    } on CoreCancelledError {
      rethrow;
    } catch (fallbackError) {
      throw _searchFallbackFailure('直播间', primaryError, fallbackError);
    }
  }

  Future<LiveSearchRoomResult> _searchLiveStreams(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    final publicResponse =
        await searchCoordinator.schedule<_KuaishouPublicJsonResponse>(
      priority: KuaishouRequestPriority.interactivePublic,
      key: 'http:search_live:${keyword.hashCode}:$page',
      traffic: KuaishouRequestTraffic.publicApi,
      scopeId: KuaishouRequestTrace.scopeId ?? 'kuaishou:search',
      timeout: const Duration(seconds: 9),
      task: () => _getPublicJson(
        "https://live.kuaishou.com/live_api/search/liveStream",
        queryParameters: {
          "keyword": keyword,
          "page": page,
          "count": _liveSearchPageSize,
          "ussid": "",
        },
        headers: _searchHeaders(keyword),
        cancellation: cancellation,
        timeout: const Duration(seconds: 4),
      ),
    );
    final result = publicResponse.data;
    _throwIfExplicitRateLimit(result);

    if (result is! Map) {
      throw _invalidSearchResponse('直播间');
    }
    final data = result["data"];
    if (data is! Map) {
      throw _invalidSearchResponse('直播间');
    }
    if (data["result"] != 1) {
      throw _searchFailure('直播间', data["message"] ?? data["msg"]);
    }

    final list = data["list"];
    if (list is! List) {
      throw _invalidSearchResponse('直播间');
    }
    final items = <LiveRoomItem>[];
    for (final item in list) {
      if (item is! Map) {
        throw _invalidSearchResponse('直播间');
      }
      _rememberCatalogRoom(
        item,
        fromAnonymousResponse: publicResponse.isAnonymous,
      );
      final room = _parseSearchLiveRoom(item);
      if (room.roomId.isNotEmpty) {
        items.add(room);
      }
    }

    return LiveSearchRoomResult(
      items: items,
      metadata: LiveSearchMetadata(
        continuation: _resolveSearchContinuation(
          data,
          page: page,
          pageSize: _liveSearchPageSize,
        ),
        origin: SearchOrigin.native,
      ),
    );
  }

  Future<LiveSearchRoomResult> _searchRoomsByOverview(
    String keyword, {
    CoreCancellation? cancellation,
  }) async {
    final overview = await _getSearchOverview(
      keyword,
      cancellation: cancellation,
    );
    final liveStreams =
        _findOverviewSectionList(overview.data as Map, "liveStreams");
    final items = <LiveRoomItem>[];
    for (final item in liveStreams) {
      if (item is! Map) {
        throw _invalidSearchResponse('概览直播间');
      }
      _rememberCatalogRoom(
        item,
        fromAnonymousResponse: overview.isAnonymous,
      );
      final room = _parseSearchLiveRoom(item);
      if (room.roomId.isNotEmpty) {
        items.add(room);
      }
    }
    return LiveSearchRoomResult(
      items: items,
      metadata: LiveSearchMetadata(
        continuation: items.isEmpty
            ? SearchContinuation.done
            : SearchContinuation.unknown,
        origin: SearchOrigin.fallback,
      ),
    );
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    Object? primaryError;
    try {
      final result = await _searchAnchors(
        keyword,
        page: page,
        cancellation: cancellation,
      );
      return result;
    } on CoreCancelledError {
      rethrow;
    } catch (error) {
      primaryError = error;
    }

    if (page > 1) {
      throw _searchFailure('主播', primaryError);
    }

    try {
      return await _searchAnchorsByOverview(
        keyword,
        cancellation: cancellation,
      );
    } on CoreCancelledError {
      rethrow;
    } catch (fallbackError) {
      throw _searchFallbackFailure('主播', primaryError, fallbackError);
    }
  }

  Future<LiveSearchAnchorResult> _searchAnchors(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    final publicResponse =
        await searchCoordinator.schedule<_KuaishouPublicJsonResponse>(
      priority: KuaishouRequestPriority.interactivePublic,
      key: 'http:search_author:${keyword.hashCode}:$page',
      traffic: KuaishouRequestTraffic.publicApi,
      scopeId: KuaishouRequestTrace.scopeId ?? 'kuaishou:search',
      timeout: const Duration(seconds: 9),
      task: () => _getPublicJson(
        "https://live.kuaishou.com/live_api/search/author",
        queryParameters: {
          "key": keyword,
          "keyword": keyword,
          "page": page,
          "count": 15,
          "ussid": "",
          "lssid": "",
        },
        headers: _searchHeaders(keyword),
        cancellation: cancellation,
        timeout: const Duration(seconds: 4),
      ),
    );
    final result = publicResponse.data;
    _throwIfExplicitRateLimit(result);

    if (result is! Map) {
      throw _invalidSearchResponse('主播');
    }
    final data = result["data"];
    if (data is! Map) {
      throw _invalidSearchResponse('主播');
    }
    if (data["result"] != 1) {
      throw _searchFailure('主播', data["message"] ?? data["msg"]);
    }

    final list = data["list"];
    if (list is! List) {
      throw _invalidSearchResponse('主播');
    }
    final items = <LiveAnchorItem>[];
    for (final item in list) {
      if (item is! Map) {
        throw _invalidSearchResponse('主播');
      }
      final anchor = _parseSearchAnchor(item);
      if (anchor.roomId.isNotEmpty) {
        items.add(anchor);
      }
    }

    return LiveSearchAnchorResult(
      items: items,
      metadata: LiveSearchMetadata(
        continuation: _resolveSearchContinuation(
          data,
          page: page,
          pageSize: 15,
        ),
        origin: SearchOrigin.native,
      ),
    );
  }

  Future<LiveSearchAnchorResult> _searchAnchorsByOverview(
    String keyword, {
    CoreCancellation? cancellation,
  }) async {
    final overview = await _getSearchOverview(
      keyword,
      cancellation: cancellation,
    );
    final authors = _findOverviewSectionList(overview.data as Map, "authors");
    final items = <LiveAnchorItem>[];
    for (final item in authors) {
      if (item is! Map) {
        throw _invalidSearchResponse('概览主播');
      }
      final anchor = _parseSearchAnchor(item);
      if (anchor.roomId.isNotEmpty) {
        items.add(anchor);
      }
    }
    return LiveSearchAnchorResult(
      items: items,
      metadata: LiveSearchMetadata(
        continuation: items.isEmpty
            ? SearchContinuation.done
            : SearchContinuation.unknown,
        origin: SearchOrigin.fallback,
      ),
    );
  }

  Future<_KuaishouPublicJsonResponse> _getSearchOverview(
    String keyword, {
    CoreCancellation? cancellation,
  }) async {
    final publicResponse =
        await searchCoordinator.schedule<_KuaishouPublicJsonResponse>(
      priority: KuaishouRequestPriority.interactivePublic,
      key: 'http:search_overview:${keyword.hashCode}',
      traffic: KuaishouRequestTraffic.publicApi,
      scopeId: KuaishouRequestTrace.scopeId ?? 'kuaishou:search',
      timeout: const Duration(seconds: 9),
      task: () => _getPublicJson(
        "https://live.kuaishou.com/live_api/search/overview",
        queryParameters: {"keyword": keyword, "ussid": ""},
        headers: _searchHeaders(keyword),
        cancellation: cancellation,
        timeout: const Duration(seconds: 4),
      ),
    );
    final result = publicResponse.data;
    _throwIfExplicitRateLimit(result);
    if (result is! Map || result["data"] is! Map) {
      throw _invalidSearchResponse('概览');
    }
    return _KuaishouPublicJsonResponse(
      result["data"] as Map,
      isAnonymous: publicResponse.isAnonymous,
    );
  }

  SearchContinuation _resolveSearchContinuation(
    Map data, {
    required int page,
    int? pageSize,
  }) {
    for (final key in const <String>[
      'hasMore',
      'hasNext',
      'hasNextPage',
    ]) {
      final value = _parseSearchBoolean(data[key]);
      if (value != null) {
        return value ? SearchContinuation.more : SearchContinuation.done;
      }
    }

    final nextPage = _parseSearchNonNegativeInt(data['nextPage']);
    if (nextPage != null) {
      return nextPage > page
          ? SearchContinuation.more
          : SearchContinuation.done;
    }

    for (final key in const <String>['totalPage', 'pageCount', 'totalPages']) {
      final totalPages = _parseSearchNonNegativeInt(data[key]);
      if (totalPages != null) {
        return page < totalPages
            ? SearchContinuation.more
            : SearchContinuation.done;
      }
    }

    if (pageSize != null) {
      for (final key in const <String>['total', 'totalCount', 'totalSize']) {
        final total = _parseSearchNonNegativeInt(data[key]);
        if (total != null) {
          return page * pageSize < total
              ? SearchContinuation.more
              : SearchContinuation.done;
        }
      }
    }
    return SearchContinuation.unknown;
  }

  bool? _parseSearchBoolean(dynamic value) {
    if (value is bool) return value;
    if (value is num) {
      if (value == 1) return true;
      if (value == 0) return false;
    }
    final normalized = value?.toString().trim().toLowerCase();
    if (normalized == 'true' || normalized == '1') return true;
    if (normalized == 'false' || normalized == '0') return false;
    return null;
  }

  int? _parseSearchNonNegativeInt(dynamic value) {
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    return parsed != null && parsed >= 0 ? parsed : null;
  }

  CoreError _invalidSearchResponse(String searchType) {
    return CoreError(
      '快手$searchType搜索响应格式错误',
      kind: CoreErrorKind.response,
    );
  }

  CoreError _searchFailure(String searchType, Object? cause) {
    if (cause is CoreError) return cause;
    return CoreError(
      '快手$searchType搜索失败',
      kind: CoreErrorKind.search,
      cause: cause,
    );
  }

  CoreError _searchFallbackFailure(
    String searchType,
    Object primaryError,
    Object fallbackError,
  ) {
    return CoreError(
      '快手$searchType搜索的主接口和概览备用接口均失败',
      kind: CoreErrorKind.search,
      cause: <Object>[primaryError, fallbackError],
    );
  }

  List _findOverviewSectionList(Map overview, String type) {
    final sections = overview["list"];
    if (sections is! List) {
      throw _invalidSearchResponse('概览');
    }
    for (final section in sections) {
      if (section is! Map) {
        throw _invalidSearchResponse('概览');
      }
      if (section["type"] == type) {
        final list = section["list"];
        if (list is! List) {
          throw _invalidSearchResponse('概览');
        }
        return list;
      }
    }
    return const [];
  }

  LiveRoomItem _parseSearchLiveRoom(dynamic item) {
    if (item is! Map) {
      return LiveRoomItem(roomId: '', title: '', cover: '', userName: '');
    }

    var author = item["author"] is Map ? item["author"] as Map : {};
    var gameInfo = item["gameInfo"] is Map ? item["gameInfo"] as Map : {};
    var cover = item["poster"]?.toString() ??
        item["coverUrl"]?.toString() ??
        gameInfo["poster"]?.toString() ??
        '';
    if (cover.isNotEmpty && !isImageUrl(cover)) {
      cover = '$cover.jpg';
    }

    return LiveRoomItem(
      roomId: _firstNonEmpty([
        author["id"],
        item["authorId"],
        item["userId"],
      ]),
      title: item["caption"]?.toString() ??
          item["title"]?.toString() ??
          author["name"]?.toString() ??
          '',
      cover: cover,
      userName:
          author["name"]?.toString() ?? item["userName"]?.toString() ?? '',
      online: _parseInt(item["watchingCount"]),
    );
  }

  LiveAnchorItem _parseSearchAnchor(dynamic item) {
    if (item is! Map) {
      return LiveAnchorItem(
        roomId: '',
        avatar: '',
        userName: '',
        liveStatus: false,
      );
    }

    return LiveAnchorItem(
      roomId: item["id"]?.toString() ?? '',
      avatar: item["avatar"]?.toString() ?? '',
      userName: item["name"]?.toString() ?? '',
      liveStatus: item["living"] == true,
    );
  }

  // ==================== 房间详情 ====================

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) {
    final source = KuaishouRequestTrace.current;
    return _getRoomDetailWithinBudget(roomId).then((detail) {
      if (detail.roomId == roomId &&
          (source == KuaishouRequestSource.userEnter ||
              source == KuaishouRequestSource.multiRoom)) {
        _rememberFollowPreview(detail);
      }
      return detail;
    }).onError<KuaishouCooldownError>(
      (error, stack) {
        if (error is! KuaishouSessionResetError && coordinator.inCooldown) {
          throw _publicRateLimitError();
        }
        Error.throwWithStackTrace(error, stack);
      },
    ).timeout(
      const Duration(seconds: 12),
      onTimeout: () => throw CoreError(
        '快手直播间加载超时，请重试',
        kind: CoreErrorKind.network,
      ),
    );
  }

  KuaishouRateLimitError _publicRateLimitError() => KuaishouRateLimitError(
        attemptedSessionKeys: const [],
        rateLimitedSessionKeys: const [],
        cooldownUntil: coordinator.cooldownUntil,
      );

  Future<LiveRoomDetail> _getRoomDetailWithinBudget(String roomId) async {
    final source = KuaishouRequestTrace.current;
    if (_isUserTriggered(source)) {
      coordinator.cancelScope(_categoryRefreshScope);
      coordinator.cancelScope('kuaishou:follow-refresh');
      searchCoordinator.cancelScope('kuaishou:search');
    }
    final firstTransport = _anonymousMode ? null : _preferredCookieTransport();

    // Playback is public whenever Kuaishou exposes a visitor URL. Probe that
    // path first even for logged-in users: an authenticated room page can
    // confirm "live" before it has populated playUrls, which would otherwise
    // hide a usable anonymous stream behind playback_missing.
    if (firstTransport != null &&
        (source == KuaishouRequestSource.userEnter ||
            source == KuaishouRequestSource.multiRoom)) {
      try {
        return await _getAnonymousPlaybackRoomDetail(
          roomId,
          source: source,
          danmakuTransport: firstTransport,
        );
      } on KuaishouRateLimitError {
        rethrow;
      } on KuaishouCooldownError {
        rethrow;
      } on KuaishouRequestCanceledError {
        rethrow;
      } catch (error) {
        CoreLog.i(
          '[ks-request] anonymous playback fallback room=${_maskRoomId(roomId)} '
          'source=${source.name} error=$error',
        );
      }
    }

    if (firstTransport == null) {
      return _getAnonymousPlaybackRoomDetail(roomId, source: source);
    }
    final attemptedSessionKeys = <String>[];
    final rateLimitedSessionKeys = <String>[];

    Future<LiveRoomDetail> requestWith(
      _KuaishouAccountTransport transport,
    ) async {
      attemptedSessionKeys.add(transport.sessionKey);
      try {
        return await _getRoomDetailForTransport(
          roomId,
          source: source,
          transport: transport,
        );
      } catch (error) {
        if (_isExplicitRateLimitError(error)) {
          rateLimitedSessionKeys.add(transport.sessionKey);
        }
        rethrow;
      }
    }

    try {
      return await requestWith(firstTransport);
    } catch (firstError, firstStackTrace) {
      // Follow refresh owns account failover at the batch level. Retrying the
      // secondary account here would make every failed room issue twice.
      if (source == KuaishouRequestSource.followStatus) {
        Error.throwWithStackTrace(firstError, firstStackTrace);
      }
      final fallbackTransport =
          _preferredCookieTransport(excluding: firstTransport);
      if (fallbackTransport != null) {
        try {
          return await requestWith(fallbackTransport);
        } catch (secondError, secondStackTrace) {
          if (rateLimitedSessionKeys.isNotEmpty) {
            coordinator.beginCooldown(
              KuaishouCooldownEvidenceTracker.rateLimitCooldownDuration,
            );
            throw KuaishouRateLimitError(
              attemptedSessionKeys: List.unmodifiable(attemptedSessionKeys),
              rateLimitedSessionKeys: List.unmodifiable(rateLimitedSessionKeys),
              cooldownUntil: coordinator.cooldownUntil,
              cause: secondError,
            );
          }
          Error.throwWithStackTrace(secondError, secondStackTrace);
        }
      }
      if (rateLimitedSessionKeys.isNotEmpty) {
        coordinator.beginCooldown(
          KuaishouCooldownEvidenceTracker.rateLimitCooldownDuration,
        );
        throw KuaishouRateLimitError(
          attemptedSessionKeys: List.unmodifiable(attemptedSessionKeys),
          rateLimitedSessionKeys: List.unmodifiable(rateLimitedSessionKeys),
          cooldownUntil: coordinator.cooldownUntil,
          cause: firstError,
        );
      }
      Error.throwWithStackTrace(firstError, firstStackTrace);
    }
  }

  static bool _isExplicitRateLimitError(Object error) =>
      error is CoreError && error.statusCode == 429;

  Future<LiveRoomDetail> _getAnonymousPlaybackRoomDetail(
    String roomId, {
    required KuaishouRequestSource source,
    _KuaishouAccountTransport? danmakuTransport,
  }) async {
    final maskedRoom = _maskRoomId(roomId);
    // playbackRecovery / roomStatusPolling / danmakuCredential 需要
    // 新鲜响应（roomDetailCacheTtlForSource 返回 null 的来源）：既不读
    // 游客快照，也不读播放缓存，播放恢复不能拿旧地址糊弄。
    final skipCache = roomDetailCacheTtlForSource(source) == null;
    if (!KuaishouRequestTrace.forceNetwork && !skipCache) {
      final snapshot = _readAnonymousRoomSnapshot(roomId);
      if (snapshot != null) {
        _logAnonymousRoomDetail(
          room: maskedRoom,
          source: source,
          detail: snapshot,
          cache: 'hit',
          retry: 0,
          reason: 'snapshot',
        );
        return _addLazyDanmakuCredentials(snapshot, danmakuTransport);
      }
    }

    final bypassPlaybackCache = skipCache || KuaishouRequestTrace.forceNetwork;
    String firstCacheState;
    if (bypassPlaybackCache) {
      firstCacheState = 'bypass';
    } else if (coordinator.logicalCachedValue<LiveRoomDetail>(
          'anonymous_playback_detail:$roomId',
        ) !=
        null) {
      firstCacheState = 'hit';
    } else {
      firstCacheState = 'miss';
    }

    final detail = await _fetchAnonymousPlaybackDetailAttempt(
      roomId: roomId,
      source: source,
      danmakuTransport: danmakuTransport,
      room: maskedRoom,
      cache: firstCacheState,
      retry: 0,
    );
    if (detail != null && _isUsableAnonymousPlaybackDetail(detail)) {
      _logAnonymousRoomDetail(
        room: maskedRoom,
        source: source,
        detail: detail,
        cache: firstCacheState,
        retry: 0,
        reason: 'ok',
      );
      return _addLazyDanmakuCredentials(detail, danmakuTransport);
    }

    // 首次详情为 live 且无可播放地址（快手冷启动窗口：房间页已确认
    // 开播但游客地址尚未下发）：用 bypassCache 受控重试一次，不递归、
    // 不加定时器。unknown 状态与解析失败不重试，保持原有失败语义；
    // 挑战页、冷却、取消、超时等异常在 _fetchAnonymousPlaybackDetailAttempt
    // 内原样上抛，同样不触发重试。
    if (detail?.resolvedLiveStatus == LiveStatusState.live) {
      _logAnonymousRoomDetail(
        room: maskedRoom,
        source: source,
        detail: detail,
        cache: firstCacheState,
        retry: 0,
        reason: 'playback_missing',
      );
      final retried = await KuaishouRequestTrace.run(
        source,
        () => _fetchAnonymousPlaybackDetailAttempt(
          roomId: roomId,
          source: source,
          danmakuTransport: danmakuTransport,
          room: maskedRoom,
          cache: 'bypass',
          retry: 1,
          bypassCache: true,
        ),
        scopeId: KuaishouRequestTrace.scopeId,
        forceNetwork: KuaishouRequestTrace.forceNetwork,
      );
      if (retried != null && _isUsableAnonymousPlaybackDetail(retried)) {
        _logAnonymousRoomDetail(
          room: maskedRoom,
          source: source,
          detail: retried,
          cache: 'bypass',
          retry: 1,
          reason: 'ok',
        );
        return _addLazyDanmakuCredentials(retried, danmakuTransport);
      }
      if (retried != null) {
        _logAnonymousRoomDetail(
          room: maskedRoom,
          source: source,
          detail: retried,
          cache: 'bypass',
          retry: 1,
          reason: 'playback_missing',
        );
      }
    }

    throw CoreError(
      '该快手直播间暂未提供游客播放地址，可登录后重试',
      kind: CoreErrorKind.response,
    );
  }

  /// 播放意图的单次匿名详情请求，统一处理挑战页与错误分类转换。
  ///
  /// 返回 null 表示 response 类 CoreError（如匿名页解析失败），调用方
  /// 按"游客播放地址缺失"兜底；其余异常（冷却、取消、超时、网络错误）
  /// 原样上抛，不触发受控重试。
  Future<LiveRoomDetail?> _fetchAnonymousPlaybackDetailAttempt({
    required String roomId,
    required KuaishouRequestSource source,
    required _KuaishouAccountTransport? danmakuTransport,
    required String room,
    required String cache,
    required int retry,
    bool bypassCache = false,
  }) async {
    try {
      return await _getAnonymousRoomDetail(
        roomId,
        source: source,
        danmakuTransport: danmakuTransport,
        requirePlayback: true,
        bypassCache: bypassCache,
      );
    } on _KuaishouChallengePageException catch (error) {
      _logAnonymousRoomDetail(
        room: room,
        source: source,
        cache: cache,
        retry: retry,
        reason: 'challenge',
      );
      throw KuaishouVerificationRequiredError(
        roomId: roomId,
        cause: error,
      );
    } on CoreError catch (error) {
      if (error.kind != CoreErrorKind.response) {
        _logAnonymousRoomDetail(
          room: room,
          source: source,
          cache: cache,
          retry: retry,
          reason: 'error',
        );
        rethrow;
      }
      _logAnonymousRoomDetail(
        room: room,
        source: source,
        cache: cache,
        retry: retry,
        reason: 'parse_failed',
      );
      return null;
    } on Object catch (error) {
      _logAnonymousRoomDetail(
        room: room,
        source: source,
        cache: cache,
        retry: retry,
        reason: 'error:${error.runtimeType}',
      );
      rethrow;
    }
  }

  /// 播放意图下可用的匿名详情：带可播放 URL，或明确下播。
  static bool _isUsableAnonymousPlaybackDetail(LiveRoomDetail detail) =>
      extractPlayableUrls(detail.data).isNotEmpty ||
      detail.resolvedLiveStatus == LiveStatusState.offline;

  /// 匿名房间详情路径的脱敏日志：仅输出掩码房间号、来源、状态、是否
  /// 有可播放地址与缓存/重试信息；严禁输出 URL、Cookie、Token、DID。
  void _logAnonymousRoomDetail({
    required String room,
    required KuaishouRequestSource source,
    LiveRoomDetail? detail,
    required String cache,
    required int retry,
    required String reason,
  }) {
    CoreLog.i(
      '[ks-request] endpoint=anonymous_room_detail room=$room '
      'source=${source.name} '
      'status=${detail?.resolvedLiveStatus.name ?? 'unknown'} '
      'playable=${detail != null && extractPlayableUrls(detail.data).isNotEmpty} '
      'cache=$cache retry=$retry reason=$reason',
    );
  }

  LiveRoomDetail _addLazyDanmakuCredentials(
    LiveRoomDetail detail,
    _KuaishouAccountTransport? transport,
  ) {
    if (transport == null ||
        detail.resolvedLiveStatus != LiveStatusState.live ||
        extractPlayableUrls(detail.data).isEmpty) {
      return detail;
    }

    // 匿名房间页可能已带出弹幕凭证（与上游同源：__INITIAL_STATE__ 的
    // liveroom.token / websocketUrls / liveStream.id）。有凭证就直接用，
    // 弹幕启动时立即连接，不再依赖迟解析链路；凭证失效导致 WS 连接
    // 最终失败时，resolver 仍可强制刷新重建。
    final pageArgs = detail.danmakuData;
    if (pageArgs is KuaishouDanmakuArgs && pageArgs.hasConnectionInfo) {
      if (pageArgs.cookie.isNotEmpty) {
        return detail;
      }
      return _withDanmakuData(
        detail,
        pageArgs.copyWith(cookie: _currentCookieHeaderFor(transport)),
      );
    }

    final sessionEpoch = transport.epoch;
    late final KuaishouDanmakuArgs args;
    args = KuaishouDanmakuArgs(
      roomId: detail.roomId,
      // The anonymous playback response is deliberately kept credential-free.
      // Resolve the authenticated stream id/token only when danmaku starts.
      liveStreamId: '',
      token: '',
      websocketUrls: const [],
      pageId: _generatePageId(),
      cookie: _currentCookieHeaderFor(transport),
      userAgent: userAgent,
      credentialResolver: () =>
          _resolveDanmakuCredentials(args, transport, sessionEpoch),
    );
    return _withDanmakuData(detail, args);
  }

  LiveRoomDetail _withDanmakuData(
    LiveRoomDetail detail,
    KuaishouDanmakuArgs args,
  ) {
    return LiveRoomDetail(
      roomId: detail.roomId,
      title: detail.title,
      titleIsFallback: detail.titleIsFallback,
      cover: detail.cover,
      userName: detail.userName,
      userAvatar: detail.userAvatar,
      online: detail.online,
      introduction: detail.introduction,
      notice: detail.notice,
      status: detail.status,
      liveStatusState: detail.liveStatusState,
      data: detail.data,
      danmakuData: args,
      url: detail.url,
      isRecord: detail.isRecord,
      showTime: detail.showTime,
      categoryId: detail.categoryId,
      categoryName: detail.categoryName,
      categoryParentId: detail.categoryParentId,
      categoryPic: detail.categoryPic,
    );
  }

  /// Side-effect-free check for "another account could still be tried".
  ///
  /// [_resolveFallbackTransport] calls [accountFallbackProvider] and may reset
  /// credentials, so it must not be used for diagnostics: doing so consumes a
  /// failover slot that the real retry is about to request.
  bool _hasUntriedFallbackAccount(_KuaishouAccountTransport attempted) {
    final active = _activeTransport;
    if (!identical(active, attempted) &&
        active.sessionKey != attempted.sessionKey &&
        _currentCookieHeaderFor(active).isNotEmpty) {
      return true;
    }
    return accountFallbackAvailabilityProvider?.call(attempted.sessionKey) ??
        false;
  }

  _KuaishouAccountTransport? _resolveFallbackTransport(
    _KuaishouAccountTransport attempted,
  ) {
    final active = _activeTransport;
    if (!identical(active, attempted) &&
        active.sessionKey != attempted.sessionKey &&
        _currentCookieHeaderFor(active).isNotEmpty) {
      return active;
    }

    final fallback = accountFallbackProvider?.call(attempted.sessionKey);
    if (fallback == null ||
        fallback.sessionKey == attempted.sessionKey ||
        fallback.cookie.trim().isEmpty) {
      return null;
    }
    final transport = _transportFor(fallback.sessionKey);
    final credentialCookie = sanitizeKuaishouCredentialCookie(fallback.cookie);
    if (transport.customCookie != credentialCookie ||
        transport.customKww != fallback.kww) {
      transport.resetCredential(
        cookie: credentialCookie,
        kww: fallback.kww,
      );
    }
    return transport;
  }

  Future<LiveRoomDetail> _getRoomDetailForTransport(
    String roomId, {
    required KuaishouRequestSource source,
    required _KuaishouAccountTransport transport,
    bool requireLive = false,
  }) {
    return coordinator.coalesce(
      key: KuaishouRequestTrace._credentialRequestKey(
        '${transport.cacheNamespace}:room_detail:$roomId:'
        '${requireLive ? "live" : "any"}',
      ),
      cacheTtl: roomDetailCacheTtlForSource(source),
      bypassCache: KuaishouRequestTrace.forceNetwork,
      task: () => _fetchRoomDetailUncoordinated(
        roomId,
        transport: transport,
        requireLive: requireLive,
      ),
    );
  }

  static bool _isUserTriggered(KuaishouRequestSource source) =>
      source == KuaishouRequestSource.userEnter ||
      source == KuaishouRequestSource.manual;

  /// Returns the detail-cache policy for a request source.
  ///
  /// Polling, playback recovery, and credential refresh need a fresh detail
  /// response, while coordinator pending de-duplication remains active.
  static Duration? roomDetailCacheTtlForSource(KuaishouRequestSource source) {
    switch (source) {
      case KuaishouRequestSource.roomStatusPolling:
      case KuaishouRequestSource.playbackRecovery:
      case KuaishouRequestSource.danmakuCredential:
        return null;
      case KuaishouRequestSource.userEnter:
      case KuaishouRequestSource.multiRoom:
      case KuaishouRequestSource.followStatus:
      case KuaishouRequestSource.manual:
      case KuaishouRequestSource.unknown:
        return _detailCacheTtl;
    }
  }

  /// 播放意图的匿名详情缓存策略。
  ///
  /// - live 且带可播放 URL：60s（沿用 anonymousStatusCacheTtl 时长）；
  /// - offline：3min；
  /// - live 无可播放 URL 与 unknown：返回 null，不入播放缓存——这类
  ///   结果不能堵住随后的进房请求；
  /// - playbackRecovery / roomStatusPolling / danmakuCredential（
  ///   roomDetailCacheTtlForSource 返回 null 的来源）：整体不缓存，
  ///   播放恢复需要新鲜响应，但 pending 合并（single-flight）仍生效。
  static Duration? anonymousPlaybackCacheTtlForSource(
    KuaishouRequestSource source,
    LiveRoomDetail detail,
  ) {
    if (roomDetailCacheTtlForSource(source) == null) return null;
    switch (detail.resolvedLiveStatus) {
      case LiveStatusState.live:
        return extractPlayableUrls(detail.data).isNotEmpty
            ? anonymousStatusCacheTtl(LiveStatusState.live)
            : null;
      case LiveStatusState.offline:
        return anonymousStatusCacheTtl(LiveStatusState.offline);
      case LiveStatusState.unknown:
        return null;
    }
  }

  /// 把请求来源映射为协调器优先级。
  KuaishouRequestPriority _priorityForSource(KuaishouRequestSource source) {
    switch (source) {
      case KuaishouRequestSource.userEnter:
      case KuaishouRequestSource.manual:
      case KuaishouRequestSource.unknown:
        return KuaishouRequestPriority.userEnter;
      case KuaishouRequestSource.multiRoom:
        return KuaishouRequestPriority.userEnter;
      case KuaishouRequestSource.playbackRecovery:
        return KuaishouRequestPriority.playbackRecovery;
      case KuaishouRequestSource.danmakuCredential:
        return KuaishouRequestPriority.danmakuCredential;
      case KuaishouRequestSource.roomStatusPolling:
        return KuaishouRequestPriority.roomStatus;
      case KuaishouRequestSource.followStatus:
        return KuaishouRequestPriority.followRefresh;
    }
  }

  /// 实际的房间详情抓取（已被协调器调度包裹，不再处理合并/缓存）。
  Future<LiveRoomDetail> _fetchRoomDetailUncoordinated(
    String roomId, {
    required _KuaishouAccountTransport transport,
    bool requireLive = false,
  }) async {
    final sessionEpoch = transport.epoch;
    final stopwatch = Stopwatch()..start();
    activeDetailRequests += 1;
    final source = KuaishouRequestTrace.current;
    // 弹幕凭证解析只需要 liveStreamId/token，不消费播放地址：强制要求
    // playUrls 会让"认证页已确认开播但地址尚未下发"的冷启动窗口必然
    // 失败（该来源也不在 allowPlaybackRetry 白名单内），是"有 Cookie 却
    // 连不上弹幕"的主要成因之一。播放地址由匿名路径独立提供。
    final requirePlayback = source != KuaishouRequestSource.followStatus &&
        source != KuaishouRequestSource.danmakuCredential;
    final allowPlaybackRetry = source == KuaishouRequestSource.userEnter ||
        source == KuaishouRequestSource.manual ||
        source == KuaishouRequestSource.multiRoom ||
        source == KuaishouRequestSource.unknown;
    final maskedRoom = _maskRoomId(roomId);
    // 本次请求开始前重置错误分类，避免沿用上一次请求的 403/429 分类
    // 造成误报（页面解析失败时应按本次实际响应分类）。
    transport.lastErrorClassification = KuaishouErrorClassification.none;
    transport.lastHealthEvent = null;
    CoreLog.i(
      '[ks-request] start endpoint=room_detail room=$maskedRoom '
      'source=${source.name} concurrency=$activeDetailRequests',
    );
    try {
      KuaishouRequestTrace._ensureCredentialRequestActive();
      final url = KuaishouLiveLink.publicRoomUrl(roomId);
      final prefetchedPage = await _getCookie(
        url,
        roomId: roomId,
        transport: transport,
      );
      _ensureCurrentSession(transport, sessionEpoch);
      KuaishouRequestTrace._ensureCredentialRequestActive();
      final prefetchMs = stopwatch.elapsedMilliseconds;

      LiveRoomDetail? detail;
      if (prefetchedPage != null && prefetchedPage.isNotEmpty) {
        detail = await _parseRoomDetail(
          prefetchedPage,
          roomId,
          transport: transport,
        );
        _ensureCurrentSession(transport, sessionEpoch);
      }
      KuaishouRequestTrace._ensureCredentialRequestActive();
      if (_needsAuthenticatedRoomPage(
            detail,
            requirePlayback: requirePlayback,
          ) &&
          _currentCookieHeaderFor(transport).isNotEmpty) {
        CoreLog.i(
          '[ks-request] fallback=with_cookie room=$maskedRoom '
          'source=${source.name} prefetchMs=$prefetchMs',
        );
        detail = await _loadRoomDetail(
          url: url,
          roomId: roomId,
          headers: _headersWithCookieFor(transport),
          transport: transport,
          sessionEpoch: sessionEpoch,
        );
        _ensureCurrentSession(transport, sessionEpoch);
      }

      // 快手冷启动时，第一次带 Cookie 的页面可能已经确认开播，
      // 但播放地址还没下发。再补一次同账号页面请求，避免把这个短暂窗口
      // 直接报成“直播间详情异常”；关注状态请求不走这条分支。
      if (allowPlaybackRetry &&
          detail?.resolvedLiveStatus == LiveStatusState.live &&
          extractPlayableUrls(detail?.data).isEmpty &&
          _currentCookieHeaderFor(transport).isNotEmpty) {
        CoreLog.i(
          '[ks-request] fallback=playback_retry room=$maskedRoom '
          'source=${source.name}',
        );
        final retriedDetail = await _loadRoomDetail(
          url: url,
          roomId: roomId,
          headers: _headersWithCookieFor(transport),
          transport: transport,
          sessionEpoch: sessionEpoch,
        );
        _ensureCurrentSession(transport, sessionEpoch);
        if (retriedDetail != null) {
          detail = retriedDetail;
        }
      }

      if (!_isCompleteRoomDetail(
        detail,
        requireLive: requireLive,
        requirePlayback: requirePlayback,
      )) {
        final isLiveWithoutPlayback =
            detail?.resolvedLiveStatus == LiveStatusState.live &&
                extractPlayableUrls(detail?.data).isEmpty;
        final isRequiredLiveMissing = requireLive &&
            detail?.resolvedLiveStatus == LiveStatusState.offline;
        CoreLog.i(
          '[ks-request] fail endpoint=room_detail room=$maskedRoom '
          'source=${source.name} totalMs=${stopwatch.elapsedMilliseconds} '
          'reason=${isLiveWithoutPlayback ? "playback_missing" : isRequiredLiveMissing ? "live_missing" : "parse_failed"} '
          'class=${transport.lastErrorClassification.name}',
        );
        final classification = transport.lastErrorClassification;
        throw CoreError(
          isLiveWithoutPlayback || isRequiredLiveMissing
              ? "当前快手账号未取得直播详情，请稍后重试"
              : "快手直播间详情解析失败，请稍后重试",
          statusCode: classification == KuaishouErrorClassification.forbidden
              ? 403
              : classification == KuaishouErrorClassification.challengePage
                  ? 403
                  : classification == KuaishouErrorClassification.rateLimited
                      ? 429
                      : 0,
          kind: classification == KuaishouErrorClassification.forbidden ||
                  classification == KuaishouErrorClassification.challengePage ||
                  classification == KuaishouErrorClassification.rateLimited ||
                  classification ==
                      KuaishouErrorClassification.credentialInvalid
              ? CoreErrorKind.http
              : CoreErrorKind.response,
        );
      }

      // Completeness guarantees a non-null detail here; partial responses have
      // already failed and therefore cannot enter the completed-value cache.
      final completeDetail = detail!;

      if (source == KuaishouRequestSource.userEnter ||
          source == KuaishouRequestSource.manual) {
        unawaited(
          _registerDid(
            transport: transport,
            sessionEpoch: sessionEpoch,
            categoryId: completeDetail.categoryId,
            categoryName: completeDetail.categoryName,
          ),
        );
      }
      CoreLog.i(
        '[ks-request] done endpoint=room_detail room=$maskedRoom '
        'source=${source.name} '
        'status=${completeDetail.liveStatusState?.name ?? "unknown"} '
        'totalMs=${stopwatch.elapsedMilliseconds}',
      );
      return completeDetail;
    } finally {
      activeDetailRequests -= 1;
    }
  }

  static bool _needsAuthenticatedRoomPage(
    LiveRoomDetail? detail, {
    required bool requirePlayback,
  }) {
    if (detail == null) return true;
    switch (detail.resolvedLiveStatus) {
      case LiveStatusState.live:
        return requirePlayback && extractPlayableUrls(detail.data).isEmpty;
      case LiveStatusState.unknown:
        return true;
      case LiveStatusState.offline:
        return false;
    }
  }

  static bool _isCompleteRoomDetail(
    LiveRoomDetail? detail, {
    bool requireLive = false,
    bool requirePlayback = true,
  }) {
    if (detail == null) return false;
    switch (detail.resolvedLiveStatus) {
      case LiveStatusState.live:
        return !requirePlayback || extractPlayableUrls(detail.data).isNotEmpty;
      case LiveStatusState.offline:
        return !requireLive;
      case LiveStatusState.unknown:
        return false;
    }
  }

  void _ensureCurrentSession(
    _KuaishouAccountTransport transport,
    int sessionEpoch,
  ) {
    if (sessionEpoch != transport.epoch) {
      throw KuaishouSessionResetError('快手 Cookie 会话已重置');
    }
  }

  /// 脱敏 roomId：只保留短哈希，避免日志中出现完整房间号。
  static String _maskRoomId(String roomId) {
    if (roomId.isEmpty) return '';
    final hash = roomId.hashCode.toRadixString(16);
    return 'room#$hash';
  }

  Future<LiveRoomDetail?> _loadRoomDetail({
    required String url,
    required String roomId,
    required Map<String, dynamic> headers,
    required _KuaishouAccountTransport transport,
    required int sessionEpoch,
  }) async {
    final maskedRoom = _maskRoomId(roomId);
    final stopwatch = Stopwatch()..start();
    final source = KuaishouRequestTrace.current;
    final authenticated = headers['cookie']?.toString().isNotEmpty == true;
    try {
      Future<String> request() {
        if (authenticated) {
          _ensureTransportAvailable(transport, source);
        }
        return HttpClient.instance.getText(
          url,
          queryParameters: const {},
          header: headers,
          timeout: const Duration(seconds: 5),
        );
      }

      // Every room-page fetch goes through the coordinator, including follow
      // refresh. Bypassing it left the lowest-priority background traffic as
      // the only path with no cooldown gate, no minimum interval and no scope
      // cancellation, which is what let a throttled state keep re-requesting.
      // App-level concurrency still bounds how many flows arrive here.
      final resultText = await coordinator.schedule<String>(
        priority: _priorityForSource(source),
        key: KuaishouRequestTrace._credentialRequestKey(
            '${transport.cacheNamespace}:http:room_page:'
            '${authenticated ? "auth" : "anon"}:$roomId'),
        logLabel: maskedRoom,
        scopeId: KuaishouRequestTrace.scopeId,
        timeout: const Duration(seconds: 5),
        task: request,
      );
      _ensureCurrentSession(transport, sessionEpoch);
      _checkRoomRateLimit(resultText, roomId);
      // A verification page can still contain a syntactically valid
      // __INITIAL_STATE__. Check the semantic error payload before parsing it
      // as an empty/offline room, otherwise the caller cannot offer an
      // in-app slider flow.
      if (looksLikeChallengePage(resultText, roomId: roomId)) {
        throw const _KuaishouChallengePageException();
      }
      if (authenticated && looksLikeCredentialInvalidPage(resultText)) {
        throw const _KuaishouCredentialInvalidException();
      }
      final hasInitialState = resultText.contains('window.__INITIAL_STATE__');
      final detail = await _parseRoomDetail(
        resultText,
        roomId,
        transport: transport,
      );
      if (detail != null) {
        _recordEndpointSuccess('room_page', transport, sessionEpoch);
      }
      CoreLog.i(
        '[ks-request] done endpoint=room_page room=$maskedRoom '
        'status=200 hasInitState=$hasInitialState '
        'parse=${detail == null ? "failed" : "ok"} '
        'ms=${stopwatch.elapsedMilliseconds}',
      );
      return detail;
    } catch (e) {
      if (sessionEpoch != transport.epoch) {
        CoreLog.i(
          '[ks-request] drop endpoint=room_page room=$maskedRoom '
          'reason=stale_session ms=${stopwatch.elapsedMilliseconds}',
        );
        return null;
      }
      if (e is KuaishouRequestCanceledError) rethrow;
      // 冷却/探针拒绝必须原样上抛：吞掉会让调用方把它误判为解析失败，
      // 弹幕凭证重试因此白白消耗预算（KuaishouDanmaku 靠这个错误类型
      // 区分"被治理层拒绝"与"真实解析失败"）。
      if (e is KuaishouCooldownError) {
        CoreLog.i(
          '[ks-request] drop endpoint=room_page room=$maskedRoom '
          'reason=cooldown ms=${stopwatch.elapsedMilliseconds}',
        );
        rethrow;
      }
      final isChallengePage = e is _KuaishouChallengePageException;
      final isCredentialInvalid = e is _KuaishouCredentialInvalidException;
      final statusCode = isCredentialInvalid
          ? 401
          : isChallengePage
              ? 403
              : e is CoreError
                  ? e.statusCode
                  : (e is DioException ? e.response?.statusCode ?? 0 : 0);
      final errorKind = e is CoreError
          ? e.kind.name
          : e is DioException
              ? e.type.name
              : e.runtimeType.toString();
      CoreLog.i(
        '[ks-request] fail endpoint=room_page room=$maskedRoom '
        'status=$statusCode kind=$errorKind '
        'ms=${stopwatch.elapsedMilliseconds}',
      );
      // Mirrors the failover rule in _getRoomDetailWithinBudget: follow refresh
      // owns account failover at the app batch level and throws straight out of
      // core, so a throttle there is terminal for this attempt. Other sources
      // still retry on the backup account, so they must not pause the host yet.
      final canFailoverAccount = source != KuaishouRequestSource.followStatus &&
          source != KuaishouRequestSource.danmakuCredential &&
          _hasUntriedFallbackAccount(transport);
      _classifyAndMaybeCooldown(
        statusCode,
        e,
        endpoint: 'room_page',
        transport: transport,
        sessionEpoch: sessionEpoch,
        cookieHeader: headers['cookie']?.toString() ?? '',
        isChallengePage: isChallengePage,
        isCredentialInvalid: isCredentialInvalid,
        canFailoverAccount: canFailoverAccount,
      );
      // A risk/limit response must terminate this detail attempt. Falling
      // through to an anonymous retry would turn one blocked request into a
      // burst and can also overwrite the useful status classification.
      if (isCredentialInvalid ||
          isChallengePage ||
          statusCode == 401 ||
          statusCode == 403 ||
          statusCode == 429) {
        if (e is CoreError) {
          rethrow;
        }
        throw CoreError(
          '快手房间页面请求被服务端拒绝',
          statusCode: statusCode,
          kind: CoreErrorKind.http,
          cause: e,
        );
      }
      return null;
    }
  }

  // 只检查目标直播间的错误字段，避免主播标题、房间号等触发全站冷却。
  static Map? _roomError(String html, String roomId) {
    final initialState = RegExp(
      r"window\.__INITIAL_STATE__\s*=\s*(.*?);",
      multiLine: false,
    ).firstMatch(html)?.group(1);
    if (initialState != null) {
      try {
        final decoded =
            jsonDecode(initialState.replaceAll('undefined', 'null'));
        final liveroom = decoded is Map ? decoded['liveroom'] : null;
        final playList = liveroom is Map ? liveroom['playList'] : null;
        if (playList is List) {
          final target = roomId.trim();
          // 限流页可能只有 errorType.url，不能用推荐房间的错误代替目标房间。
          final matching = playList.whereType<Map>().where((room) {
            if (target.isEmpty || _matchesRoomId(room, target)) return true;
            final error = room['errorType'];
            if (error is! Map) return false;
            final url = error['url']?.toString().trim() ?? '';
            if (url.isNotEmpty) return Uri.tryParse(url)?.path == '/u/$target';
            final author = room['author'];
            return playList.length == 1 &&
                (author is! Map || author['id'] == null) &&
                room['authorId'] == null &&
                room['userId'] == null;
          });
          final room = selectLiveRoomFromPlayList(matching, target);
          final error = room?['errorType'];
          if (error is Map) return error;
        }
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  static bool looksLikeChallengePage(String html, {String roomId = ''}) {
    if (html.contains('window.__INITIAL_STATE__')) {
      final error = _roomError(html, roomId);
      if (error == null) return false;
      final text = '${error['title'] ?? ''} ${error['content'] ?? ''}';
      return error['type']?.toString() == '400002' ||
          text.contains('滑块验证') ||
          text.contains('安全验证') ||
          text.toLowerCase().contains('captcha');
    }
    final lower = html.toLowerCase();
    return lower.contains('captcha') ||
        lower.contains('security_verify') ||
        lower.contains('verify-center') ||
        lower.contains('verifycenter') ||
        html.contains('人机验证') ||
        html.contains('安全验证') ||
        html.contains('400010') ||
        html.contains('访问太快') ||
        html.contains('请求频繁') ||
        html.contains('访问过于频繁') ||
        html.contains('风控');
  }

  static bool looksLikeExplicitRateLimitText(String html) {
    return html.contains('400010') ||
        html.contains('访问太快') ||
        html.contains('请求过快') ||
        html.contains('请求频繁') ||
        html.contains('访问过于频繁');
  }

  static bool _hasRateLimitError(Map error) {
    for (final key in const ['type', 'code', 'result', 'error_code']) {
      final code = error[key]?.toString();
      if (code == '400010' || code == '429') return true;
    }
    return const [
      'title',
      'content',
      'message',
      'msg',
      'error_msg',
      'errorMsg'
    ].any(
        (key) => looksLikeExplicitRateLimitText(error[key]?.toString() ?? ''));
  }

  static void _checkRoomRateLimit(String html, String roomId) {
    if (html.contains('window.__INITIAL_STATE__')) {
      if (!html.contains('"errorType"')) return;
      final error = _roomError(html, roomId);
      if (error == null || !_hasRateLimitError(error)) return;
    } else if (!looksLikeExplicitRateLimitText(html)) {
      return;
    }
    throw CoreError('快手访问过于频繁，请稍后重试',
        statusCode: 429, kind: CoreErrorKind.http);
  }

  void _throwIfExplicitRateLimit(dynamic response) {
    final text = response is String ? response : jsonEncode(response);
    if (!looksLikeExplicitRateLimitText(text)) return;
    throw CoreError(
      '快手访问过于频繁，请稍后重试',
      statusCode: 429,
      kind: CoreErrorKind.http,
    );
  }

  bool? _parseResponseBoolean(dynamic value) {
    if (value is bool) return value;
    if (value == 1 || value?.toString().toLowerCase() == 'true') return true;
    if (value == 0 || value?.toString().toLowerCase() == 'false') return false;
    return null;
  }

  static bool looksLikeCredentialInvalidPage(String html) {
    if (html.contains('window.__INITIAL_STATE__')) {
      return false;
    }
    final lower = html.toLowerCase();
    return html.contains('登录已失效') ||
        html.contains('登录状态已失效') ||
        html.contains('请重新登录') ||
        html.contains('账号登录状态失效') ||
        lower.contains('passport.kuaishou.com/login');
  }

  /// 根据响应分类并记录登录会话的连续拒绝证据。
  ///
  /// [canFailoverAccount] 为 true 时表示调用方还会用另一个账号重试，此时
  /// 单账号被限流不是设备级证据，不能启动全局冷却。
  void _classifyAndMaybeCooldown(
    int statusCode,
    Object error, {
    required String endpoint,
    required _KuaishouAccountTransport transport,
    required int sessionEpoch,
    required String cookieHeader,
    bool isChallengePage = false,
    bool isCredentialInvalid = false,
    bool canFailoverAccount = false,
  }) {
    if (isCredentialInvalid || statusCode == 401) {
      transport.lastErrorClassification =
          KuaishouErrorClassification.credentialInvalid;
      transport.hardBlocked = true;
      transport.lastHealthEvent = KuaishouAccountHealthEvent.credentialInvalid;
      _emitAccountHealthEvent(
        transport,
        KuaishouAccountHealthEvent.credentialInvalid,
      );
      return;
    }
    final immediateCooldown =
        KuaishouCooldownEvidenceTracker.immediateCooldownForStatus(statusCode);
    if (immediateCooldown != null) {
      transport.lastErrorClassification =
          KuaishouErrorClassification.rateLimited;
      // 429 is device/session-level evidence, not credential invalidation.
      // The app uses this event for a short slot cooldown and one-way fallback.
      transport.lastHealthEvent = KuaishouAccountHealthEvent.rateLimited;
      _emitAccountHealthEvent(
        transport,
        KuaishouAccountHealthEvent.rateLimited,
      );
      // Arm the global cooldown only when this attempt is terminal. Without it
      // the coordinator's cooldown gate is never entered, so background follow
      // refresh, status polling and credential retries resume on the next tick
      // and re-trigger the same limit. When the caller can still fall back to
      // another account, one throttled account is not device-level evidence
      // and a host-wide pause would kill that working recovery path. Public
      // JSON business codes never reach this method, so catalog/search
      // throttling still fails locally with no host pause.
      if (!canFailoverAccount) {
        coordinator.beginCooldown(immediateCooldown);
      }
      return;
    }
    if (statusCode == 403) {
      transport.lastErrorClassification = isChallengePage
          ? KuaishouErrorClassification.challengePage
          : KuaishouErrorClassification.forbidden;
      transport.lastHealthEvent = null;
      return;
    }
    if (statusCode >= 400) {
      transport.lastErrorClassification = KuaishouErrorClassification.httpError;
      return;
    }
    if (error is CoreError &&
        (error.kind == CoreErrorKind.network ||
            error.kind == CoreErrorKind.http)) {
      transport.lastErrorClassification =
          KuaishouErrorClassification.networkError;
      return;
    }
    transport.lastErrorClassification = KuaishouErrorClassification.none;
  }

  void _recordEndpointSuccess(
    String endpoint,
    _KuaishouAccountTransport transport,
    int sessionEpoch,
  ) {
    if (sessionEpoch == transport.epoch) {
      transport.cooldownEvidenceTracker.recordSuccess(
        endpoint: endpoint,
        sessionEpoch: sessionEpoch,
      );
    }
  }

  void _ensureTransportAvailable(
    _KuaishouAccountTransport transport,
    KuaishouRequestSource source,
  ) {
    // Keep the original Cookie request behavior: every attempt reaches the
    // selected account. A failed primary attempt is handled by the caller's
    // secondary-account fallback instead of a host-wide or slot-wide gate.
  }

  void _emitAccountHealthEvent(
    _KuaishouAccountTransport transport,
    KuaishouAccountHealthEvent event,
  ) {
    onAccountSessionHealthEvent?.call(transport.sessionKey, event);
    onAccountHealthEvent?.call(event);
  }

  Future<LiveRoomDetail?> _parseRoomDetail(
    String resultText,
    String roomId, {
    _KuaishouAccountTransport? transport,
    bool allowDanmaku = true,
  }) async {
    try {
      final text = RegExp(
        r"window\.__INITIAL_STATE__=(.*?);",
        multiLine: false,
      ).firstMatch(resultText)?.group(1);
      if (text == null) {
        return null;
      }

      final transferData = text.replaceAll("undefined", "null");
      final jsonObj = jsonDecode(transferData);
      final liveroom = jsonObj["liveroom"];
      if (liveroom is! Map) {
        return null;
      }
      final playList = liveroom["playList"];
      if (playList is! List || playList.isEmpty) {
        return null;
      }
      final rooms = playList.whereType<Map>().toList(growable: false);
      if (rooms.isEmpty) {
        return null;
      }

      final selected = selectLiveRoomFromPlayList(playList, roomId);
      if (selected == null) {
        return null;
      }
      final liveState = resolveLiveState(selected);

      final liveStream = _resolveLiveStream(selected);
      final author =
          selected["author"] is Map ? selected["author"] as Map : const {};
      final gameInfo =
          selected["gameInfo"] is Map ? selected["gameInfo"] as Map : const {};
      final resolvedRoomId = author["id"]?.toString() ?? roomId;
      final liveStreamId = liveStream["id"]?.toString().trim() ?? '';
      final playUrls = liveStream["playUrls"] ?? selected["playUrls"];

      final websocketUrls = _extractWebsocketUrls(<dynamic>[
        liveroom,
        selected,
      ]);
      var danmakuToken = liveroom["token"]?.toString().trim() ?? '';
      if (danmakuToken.isEmpty) {
        danmakuToken = _extractDanmakuToken(<dynamic>[liveroom, selected]);
      }
      if (danmakuToken.isEmpty || websocketUrls.isEmpty) {
        CoreLog.i(
          '[ks-danmaku] room_page empty room=${_maskRoomId(roomId)} '
          'token=${danmakuToken.isNotEmpty} urls=${websocketUrls.length} '
          'rateLimit=${looksLikeExplicitRateLimitText(resultText)} '
          'challenge=${looksLikeChallengePage(resultText, roomId: roomId)}',
        );
      }

      var cover = liveStream["poster"]?.toString() ??
          selected["poster"]?.toString() ??
          '';
      if (cover.isNotEmpty && !isImageUrl(cover)) {
        cover = '$cover.jpg';
      }

      KuaishouDanmakuArgs? danmakuArgs;
      if (allowDanmaku && transport != null) {
        final sessionEpoch = transport.epoch;
        late final KuaishouDanmakuArgs resolvedArgs;
        resolvedArgs = KuaishouDanmakuArgs(
          roomId: resolvedRoomId,
          liveStreamId: liveStreamId,
          token: danmakuToken,
          websocketUrls: websocketUrls,
          pageId: _generatePageId(),
          expTag: liveStream["expTag"]?.toString() ?? '',
          attach: selected["expTag"]?.toString() ?? '',
          cookie: _currentCookieHeaderFor(transport),
          userAgent: userAgent,
          // resolver 被调用时（凭证缺失的 start、或 WS 连接最终失败后的
          // 兜底刷新），都应重新抓取认证页面而不是复用当前 args。
          credentialResolver: () => _resolveDanmakuCredentials(
            resolvedArgs,
            transport,
            sessionEpoch,
          ),
        );
        danmakuArgs = resolvedArgs;
      }

      final title = _roomTitle(selected);
      return LiveRoomDetail(
        roomId: resolvedRoomId,
        title: title.title,
        titleIsFallback: title.fallback,
        cover: cover,
        userName: author["name"]?.toString() ?? '',
        userAvatar: author["avatar"]?.toString() ?? '',
        online:
            liveState == LiveStatusState.live ? resolveRoomOnline(selected) : 0,
        introduction: author["description"]?.toString(),
        notice: author["description"]?.toString(),
        status: liveState == LiveStatusState.live,
        liveStatusState: liveState,
        url: KuaishouLiveLink.publicRoomUrl(resolvedRoomId),
        data: playUrls,
        danmakuData: danmakuArgs,
        categoryId: gameInfo["id"]?.toString(),
        categoryName: gameInfo["name"]?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Extract websocket endpoints from the different payload shapes returned
  /// by the room page and websocketinfo endpoint.  The API has used all of
  /// these spellings over time, sometimes nested under websocketInfo.
  static List<String> _extractWebsocketUrls(Iterable<dynamic> roots) {
    final urls = <String>[];
    final seen = <String>{};
    final visited = <Object>{};
    const keys = {
      'websocketurls',
      'websocketaddresses',
      'websocketinfo',
    };
    void add(dynamic value) {
      if (value is String) {
        final candidate = value.trim();
        final uri = Uri.tryParse(candidate);
        if (uri != null &&
            (uri.scheme.toLowerCase() == 'ws' ||
                uri.scheme.toLowerCase() == 'wss') &&
            uri.host.isNotEmpty &&
            seen.add(candidate)) {
          urls.add(candidate);
        }
        return;
      }
      if (value is Iterable) {
        for (final item in value) {
          add(item);
        }
        return;
      }
      if (value is! Map || !visited.add(value)) return;
      for (final entry in value.entries) {
        final key = entry.key.toString().toLowerCase();
        if (keys.contains(key)) {
          add(entry.value);
        } else if (entry.value is Map || entry.value is Iterable) {
          add(entry.value);
        }
      }
    }

    for (final root in roots) {
      add(root);
    }
    return urls;
  }

  static String _extractDanmakuToken(Iterable<dynamic> roots) {
    final visited = <Object>{};
    const keys = {'token', 'websockettoken', 'wstoken'};
    String? found;
    void walk(dynamic value) {
      if (found != null) return;
      if (value is String) return;
      if (value is Iterable) {
        for (final item in value) {
          walk(item);
        }
        return;
      }
      if (value is! Map || !visited.add(value)) return;
      for (final entry in value.entries) {
        final key = entry.key.toString().toLowerCase();
        if (keys.contains(key) &&
            entry.value is String &&
            entry.value.toString().trim().isNotEmpty) {
          found = entry.value.toString().trim();
          return;
        }
        if (entry.value is Map || entry.value is Iterable) walk(entry.value);
      }
    }

    for (final root in roots) {
      walk(root);
    }
    return found ?? '';
  }

  Future<_KuaishouWebsocketInfo> _getWebsocketInfoWithRetry({
    required String roomId,
    required String liveStreamId,
    required _KuaishouAccountTransport transport,
  }) async {
    return _getWebsocketInfo(
      roomId: roomId,
      liveStreamId: liveStreamId,
      transport: transport,
    ).timeout(
      // 协调器串行队列（最小间隔+抖动+排队）本身就可能占用 1s 以上，
      // 2s 会把正常请求也掐掉；协调器内层已有 5s 超时，这里只兜底。
      const Duration(seconds: 6),
      onTimeout: _KuaishouWebsocketInfo.empty,
    );
  }

  Future<KuaishouDanmakuArgs?> _resolveDanmakuCredentials(
    KuaishouDanmakuArgs initial,
    _KuaishouAccountTransport transport,
    int sessionEpoch,
  ) async {
    final cancellation = KuaishouRequestTrace._credentialCancellation;
    final scopeId = KuaishouRequestTrace.scopeId;
    void cancelQueuedRequests() {
      if (cancellation != null && scopeId != null) {
        coordinator.cancelScope(scopeId);
      }
    }

    cancellation?.addListener(cancelQueuedRequests);
    try {
      KuaishouRequestTrace._ensureCredentialRequestActive();
      _ensureCurrentSession(transport, sessionEpoch);
      // A disconnected socket may have used an expired token. Read the
      // authenticated page again even if the initial arguments were complete.
      final freshDetail = await KuaishouRequestTrace.run(
        KuaishouRequestSource.danmakuCredential,
        () => _getRoomDetailForTransport(
          initial.roomId,
          source: KuaishouRequestSource.danmakuCredential,
          transport: transport,
          requireLive: true,
        ),
      ).timeout(const Duration(seconds: 10));
      KuaishouRequestTrace._ensureCredentialRequestActive();
      _ensureCurrentSession(transport, sessionEpoch);
      final freshArgs = freshDetail.danmakuData;
      final args = freshArgs is KuaishouDanmakuArgs
          ? freshArgs
          : initial.copyWith(token: '', websocketUrls: const []);
      if (args.hasConnectionInfo) return args;
      if (args.liveStreamId.isEmpty) return null;

      final info = await KuaishouRequestTrace.run(
        KuaishouRequestSource.danmakuCredential,
        () => _getWebsocketInfoWithRetry(
          roomId: args.roomId,
          liveStreamId: args.liveStreamId,
          transport: transport,
        ),
      );
      KuaishouRequestTrace._ensureCredentialRequestActive();
      _ensureCurrentSession(transport, sessionEpoch);
      final resolved = args.copyWith(
        token: args.token.isNotEmpty ? args.token : info.token,
        websocketUrls: args.websocketUrls.isNotEmpty
            ? args.websocketUrls
            : info.websocketUrls,
      );
      return resolved.hasConnectionInfo ? resolved : null;
    } on TimeoutException {
      return null;
    } finally {
      cancelQueuedRequests();
      cancellation?.removeListener(cancelQueuedRequests);
    }
  }

  @override
  Future<LiveStatusState> getLiveStatusState({required String roomId}) async {
    return getAnonymousLiveStatusState(roomId: roomId);
  }

  static String followTitle(LiveRoomDetail detail) =>
      detail.titleIsFallback ? '' : detail.title.trim();

  static LiveRoomDetail _previewOf(LiveRoomDetail room,
      [LiveRoomDetail? extra]) {
    return LiveRoomDetail(
      roomId: room.roomId,
      title: _firstNonEmpty(
          [followTitle(room), if (extra != null) followTitle(extra)]),
      cover: _firstNonEmpty([room.cover, extra?.cover]),
      userName: _firstNonEmpty([room.userName, extra?.userName]),
      userAvatar: _firstNonEmpty([room.userAvatar, extra?.userAvatar]),
      online: room.online,
      status: room.status,
      liveStatusState: room.resolvedLiveStatus,
      url: room.url,
      showTime: room.showTime,
    );
  }

  void _rememberFollowPreview(LiveRoomDetail detail) {
    final now = _now();
    _followPreviews.removeWhere((_, entry) => !entry.expiresAt.isAfter(now));
    final previous = _followPreviews.remove(detail.roomId);
    if (detail.resolvedLiveStatus == LiveStatusState.offline) return;
    if (_followPreviews.length >= _anonymousRoomSnapshotCapacity) {
      _followPreviews.remove(_followPreviews.keys.first);
    }
    _followPreviews[detail.roomId] = _KuaishouRoomSnapshot(
      _previewOf(detail, previous?.detail),
      now.add(_anonymousRoomSnapshotTtl),
    );
  }

  /// 关注状态和可见卡片共享公开页。仅对已确认开播且缺字段的卡片
  /// 用当前登录账号补一次，补齐失败不能改变公开状态。
  Future<LiveRoomDetail?> getFollowRoomDetail({
    required String roomId,
    bool supplement = false,
  }) async {
    final snapshot = _followPreviews[roomId];
    final recent = snapshot != null && snapshot.expiresAt.isAfter(_now())
        ? snapshot.detail
        : null;
    final LiveRoomDetail preview;
    if (recent != null &&
        recent.resolvedLiveStatus == LiveStatusState.live &&
        !KuaishouRequestTrace.forceNetwork) {
      preview = recent;
    } else {
      if (coordinator.inCooldown) return null;
      final public = await coordinator.coalesce<LiveRoomDetail?>(
        key: 'follow_public:$roomId',
        bypassCache: KuaishouRequestTrace.forceNetwork,
        // 成功结果由 anonymous_public_detail 缓存，短暂记住失败避免立即重试。
        cacheTtlForValue: (value) => value == null
            ? anonymousStatusCacheTtl(LiveStatusState.unknown)
            : null,
        task: () async {
          try {
            final detail = await _getAnonymousRoomDetail(
              roomId,
              source: KuaishouRequestSource.followStatus,
            );
            return detail.roomId == roomId ? detail : null;
          } on _KuaishouChallengePageException catch (error) {
            throw KuaishouVerificationRequiredError(
                roomId: roomId, cause: error);
          } on KuaishouRequestCanceledError {
            rethrow;
          } catch (_) {
            return null;
          }
        },
      );
      if (public == null) return null;
      if (public.resolvedLiveStatus != LiveStatusState.live) {
        if (public.resolvedLiveStatus == LiveStatusState.offline) {
          _followPreviews.remove(roomId);
        }
        return _previewOf(public);
      }
      preview = _previewOf(public, recent);
    }
    if (!supplement ||
        _anonymousMode ||
        coordinator.inCooldown ||
        (preview.title.isNotEmpty &&
            preview.cover.isNotEmpty &&
            preview.userName.isNotEmpty &&
            preview.userAvatar.isNotEmpty)) {
      return preview;
    }
    final transport = _activeTransport;
    if (transport.hardBlocked || transport.customCookie.isEmpty) return preview;
    final epoch = transport.epoch;
    final extra = await coordinator.coalesce<LiveRoomDetail?>(
      key: '${transport.cacheNamespace}:follow_extra:$roomId',
      cacheTtl: _anonymousRoomSnapshotTtl,
      task: () async {
        try {
          final detail = await _loadRoomDetail(
            url: KuaishouLiveLink.publicRoomUrl(roomId),
            roomId: roomId,
            headers: _headersWithCookieFor(transport),
            transport: transport,
            sessionEpoch: epoch,
          );
          return detail != null &&
                  detail.roomId == roomId &&
                  detail.resolvedLiveStatus == LiveStatusState.live
              ? _previewOf(detail)
              : null;
        } on KuaishouRequestCanceledError {
          rethrow;
        } catch (_) {
          // _loadRoomDetail 已处理账号健康与冷却，不再尝试其他账号。
          return null;
        }
      },
    );
    if (extra == null ||
        _anonymousMode ||
        epoch != transport.epoch ||
        !identical(transport, _activeTransport)) {
      return preview;
    }
    return _previewOf(preview, extra);
  }

  /// Follow-list status is always read from the anonymous public page. A
  /// Cookie is reserved for danmaku credentials and must not turn a transient
  /// authenticated room-page failure into a false offline state.
  Future<LiveStatusState> getFollowLiveStatusState({
    required String roomId,
  }) =>
      getAnonymousLiveStatusState(roomId: roomId);

  /// Anonymous public-page status path. Follow refresh only uses this when no
  /// authenticated account is available or authenticated parsing has a normal
  /// non-rate-limit failure.
  Future<LiveStatusState> getAnonymousLiveStatusState({
    required String roomId,
  }) {
    return coordinator.coalesce(
      key: 'anonymous_live_status:$roomId',
      cacheTtlForValue: anonymousStatusCacheTtl,
      bypassCache: KuaishouRequestTrace.forceNetwork,
      task: () => KuaishouRequestTrace.run(
        KuaishouRequestSource.followStatus,
        () async {
          try {
            final detail = await _getAnonymousRoomDetail(
              roomId,
              source: KuaishouRequestSource.followStatus,
            );
            return detail.resolvedLiveStatus;
          } on _KuaishouChallengePageException catch (e) {
            throw KuaishouVerificationRequiredError(
              roomId: roomId,
              cause: e,
            );
          } catch (_) {
            return LiveStatusState.unknown;
          }
        },
        scopeId: KuaishouRequestTrace.scopeId,
        forceNetwork: KuaishouRequestTrace.forceNetwork,
      ),
    );
  }

  /// 匿名公共房间页详情。
  ///
  /// [requirePlayback] 区分两种消费语义：
  /// - 状态意图（关注刷新等只关心直播状态）：允许 "live 无播放地址"
  ///   的合法状态结果进入 `anonymous_public_detail` 状态缓存，TTL 沿用
  ///   anonymousStatusCacheTtl（live 60s / offline 3min / unknown 30s）；
  /// - 播放意图（进房 / 播放恢复）：使用独立的
  ///   `anonymous_playback_detail` 逻辑缓存键，只有 "live 且带可播放
  ///   URL" 或 "offline" 的结果才入缓存，"live 无 URL" 的结果不得写入
  ///   播放缓存，避免堵住随后的进房请求。
  /// 两种意图共用 `http:anonymous_public_detail` 物理请求键，
  /// single-flight 去重对跨意图的并发请求仍然生效。
  Future<LiveRoomDetail> _getAnonymousRoomDetail(
    String roomId, {
    required KuaishouRequestSource source,
    _KuaishouAccountTransport? danmakuTransport,
    bool requirePlayback = false,
    bool bypassCache = false,
  }) {
    final cacheKey = requirePlayback
        ? 'anonymous_playback_detail:$roomId'
        : 'anonymous_public_detail:$roomId';
    final skipPlaybackCache =
        requirePlayback && roomDetailCacheTtlForSource(source) == null;
    return coordinator.coalesce(
      key: cacheKey,
      cacheTtlForValue: requirePlayback
          ? (detail) => anonymousPlaybackCacheTtlForSource(source, detail)
          : (detail) => anonymousStatusCacheTtl(detail.resolvedLiveStatus),
      bypassCache:
          bypassCache || KuaishouRequestTrace.forceNetwork || skipPlaybackCache,
      task: () async {
        final url = KuaishouLiveLink.publicRoomUrl(roomId);
        final response = await coordinator.schedule<Response<String>>(
          priority: _priorityForSource(source),
          key: 'http:anonymous_public_detail:$roomId',
          scopeId: KuaishouRequestTrace.scopeId,
          logLabel: _maskRoomId(roomId),
          task: () async {
            // 在队列释放前识别限流，避免先放行下一间房或误判恢复成功。
            try {
              final response = await _anonymousDio.get<String>(
                url,
                options: Options(
                  headers: _headers,
                  responseType: ResponseType.plain,
                ),
              );
              if (response.statusCode != 429) {
                _checkRoomRateLimit(response.data ?? '', roomId);
                return response;
              }
            } on DioException catch (error) {
              if (error.response?.statusCode != 429) rethrow;
            } on CoreError catch (error) {
              if (error.statusCode != 429) rethrow;
            }
            coordinator.beginCooldown(
              KuaishouCooldownEvidenceTracker.rateLimitCooldownDuration,
            );
            throw _publicRateLimitError();
          },
        );
        final html = response.data ?? '';
        if (looksLikeChallengePage(html, roomId: roomId)) {
          throw const _KuaishouChallengePageException();
        }
        final detail = await _parseRoomDetail(
          html,
          roomId,
          // 登录用户的匿名播放路径：房间页里已带出的弹幕凭证（若有）
          // 直接随详情返回，弹幕可立即连接；transport 为空（纯状态
          // 轮询）时保持无凭证行为。
          transport: danmakuTransport,
        );
        if (detail == null) {
          throw CoreError(
            '快手匿名直播间详情解析失败',
            statusCode: response.statusCode ?? 0,
            kind: CoreErrorKind.response,
          );
        }
        // 状态/播放意图解析出的 live 可播放详情回填游客快照，供随后
        // 的进房复用；无 URL 或非 live 的详情由各意图自行处理。
        _rememberAnonymousDetailSnapshot(detail);
        return detail;
      },
    );
  }

  static Duration anonymousStatusCacheTtl(LiveStatusState state) {
    switch (state) {
      case LiveStatusState.live:
        return const Duration(seconds: 60);
      case LiveStatusState.offline:
        return const Duration(minutes: 3);
      case LiveStatusState.unknown:
        return const Duration(seconds: 30);
    }
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    return await getLiveStatusState(roomId: roomId) == LiveStatusState.live;
  }

  // ==================== 清晰度 ====================

  @override
  Future<List<LivePlayQuality>> getPlayQualites({
    required LiveRoomDetail detail,
  }) async {
    final qualities = <LivePlayQuality>[];
    final seenUrls = <String>{};

    void collect(
      dynamic value, {
      String inheritedName = '默认',
      int inheritedSort = 0,
    }) {
      if (value is String) {
        for (final url in extractPlayableUrls(value)) {
          if (seenUrls.add(url)) {
            qualities.add(
              LivePlayQuality(
                quality: inheritedName,
                sort: inheritedSort,
                data: <String>[url],
              ),
            );
          }
        }
        return;
      }
      if (value is Iterable) {
        for (final item in value) {
          collect(
            item,
            inheritedName: inheritedName,
            inheritedSort: inheritedSort,
          );
        }
        return;
      }
      if (value is! Map) {
        return;
      }

      final name = value["name"]?.toString().trim().isNotEmpty == true
          ? value["name"].toString()
          : value["shortName"]?.toString().trim().isNotEmpty == true
              ? value["shortName"].toString()
              : inheritedName;
      final level = value["level"];
      final sort = level is num
          ? level.toInt()
          : int.tryParse(level?.toString() ?? '') ?? inheritedSort;
      final directUrls = extractPlayableUrls(value["url"]);
      for (final url in directUrls) {
        if (seenUrls.add(url)) {
          qualities.add(
            LivePlayQuality(
              quality: name,
              sort: sort,
              data: <String>[url],
            ),
          );
        }
      }
      for (final entry in value.entries) {
        if (entry.key == "url") continue;
        collect(entry.value, inheritedName: name, inheritedSort: sort);
      }
    }

    final data = detail.data;
    if (data is Map && data["h264"] != null) {
      collect(data["h264"]);
      if (qualities.isEmpty) {
        collect(data);
      }
    } else {
      collect(data);
    }

    qualities.sort((a, b) => b.sort.compareTo(a.sort));
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) async {
    return LivePlayUrl(urls: extractPlayableUrls(quality.data));
  }

  // ==================== Cookie 管理 ====================

  Future<String?> _getCookie(
    String url, {
    String roomId = '',
    required _KuaishouAccountTransport transport,
  }) async {
    final sessionEpoch = transport.epoch;
    final maskedRoom = _maskRoomId(roomId);
    final stopwatch = Stopwatch()..start();
    _ensureSession(transport);
    final dio = transport.sessionDio!;
    final cookieJar = transport.sessionCookieJar!;
    final requestHeaders = _headersWithCookieFor(transport);
    final requestCookieHeader = requestHeaders['cookie']?.toString() ?? '';
    final source = KuaishouRequestTrace.current;
    try {
      Future<Response<String>> request() {
        _ensureTransportAvailable(transport, source);
        return dio
            .get<String>(
              url,
              options: Options(
                headers: requestHeaders,
                responseType: ResponseType.plain,
              ),
            )
            .timeout(const Duration(seconds: 4));
      }

      // Like the room-page fetch, the Cookie handshake must go through the
      // coordinator for every source. Leaving follow refresh outside meant the
      // background path skipped the cooldown gate and kept issuing handshakes
      // while the host was supposed to be paused.
      final response = await coordinator.schedule<Response<String>>(
        priority: _priorityForSource(source),
        key: KuaishouRequestTrace._credentialRequestKey(
            '${transport.cacheNamespace}:http:cookie_handshake:$roomId'),
        logLabel: maskedRoom,
        scopeId: KuaishouRequestTrace.scopeId,
        timeout: const Duration(seconds: 5),
        task: request,
      );
      final responseStatus = response.statusCode ?? 0;
      _checkRoomRateLimit(response.data ?? '', roomId);
      if (responseStatus == 401 ||
          responseStatus == 403 ||
          responseStatus == 429) {
        // Let the catch block classify this response exactly once.
        throw CoreError(
          '快手 Cookie 握手被服务端拒绝',
          statusCode: responseStatus,
          kind: CoreErrorKind.http,
        );
      }
      if (looksLikeCredentialInvalidPage(response.data ?? '')) {
        throw const _KuaishouCredentialInvalidException();
      }
      if (looksLikeChallengePage(response.data ?? '', roomId: roomId)) {
        // A 200 challenge page is not a successful handshake. Route it
        // through the catch below so the real response contributes exactly
        // one endpoint-scoped rejection observation.
        throw const _KuaishouChallengePageException();
      }
      _ensureCurrentSession(transport, sessionEpoch);
      _recordEndpointSuccess('cookie_handshake', transport, sessionEpoch);
      List<Cookie> cookies = await cookieJar.loadForRequest(Uri.parse(url));
      if (sessionEpoch != transport.epoch) {
        CoreLog.i(
          '[ks-request] drop endpoint=cookie_handshake room=$maskedRoom '
          'reason=stale_session ms=${stopwatch.elapsedMilliseconds}',
        );
        return null;
      }
      final cookieValues = _parseCookieHeader(transport.customCookie);
      for (var i = 0; i < cookies.length; i++) {
        cookieValues[cookies[i].name] = cookies[i].value;
      }
      transport.cookieObj = cookieValues;
      transport.cookie = _formatCookieHeader(cookieValues);
      CoreLog.i(
        '[ks-request] done endpoint=cookie_handshake room=$maskedRoom '
        'status=${response.statusCode ?? 0} '
        'ms=${stopwatch.elapsedMilliseconds}',
      );
      return response.data;
    } catch (e) {
      if (sessionEpoch != transport.epoch) {
        CoreLog.i(
          '[ks-request] drop endpoint=cookie_handshake room=$maskedRoom '
          'reason=stale_session ms=${stopwatch.elapsedMilliseconds}',
        );
        return null;
      }
      if (e is KuaishouRequestCanceledError) rethrow;
      // 同 room_page：冷却/探针拒绝原样上抛，供弹幕层识别并暂停预算消耗。
      if (e is KuaishouCooldownError) {
        CoreLog.i(
          '[ks-request] drop endpoint=cookie_handshake room=$maskedRoom '
          'reason=cooldown ms=${stopwatch.elapsedMilliseconds}',
        );
        rethrow;
      }
      final isChallengePage = e is _KuaishouChallengePageException;
      final isCredentialInvalid = e is _KuaishouCredentialInvalidException;
      final statusCode = isCredentialInvalid
          ? 401
          : isChallengePage
              ? 403
              : e is CoreError
                  ? e.statusCode
                  : (e is DioException ? e.response?.statusCode ?? 0 : 0);
      final kind = e is DioException ? e.type.name : e.runtimeType.toString();
      CoreLog.i(
        '[ks-request] fail endpoint=cookie_handshake room=$maskedRoom '
        'status=$statusCode kind=$kind ms=${stopwatch.elapsedMilliseconds}',
      );
      _classifyAndMaybeCooldown(
        statusCode,
        e,
        endpoint: 'cookie_handshake',
        transport: transport,
        sessionEpoch: sessionEpoch,
        cookieHeader: requestCookieHeader,
        isChallengePage: isChallengePage,
        isCredentialInvalid: isCredentialInvalid,
        canFailoverAccount: source != KuaishouRequestSource.followStatus &&
            source != KuaishouRequestSource.danmakuCredential &&
            _hasUntriedFallbackAccount(transport),
      );
      if (isCredentialInvalid ||
          isChallengePage ||
          statusCode == 401 ||
          statusCode == 403 ||
          statusCode == 429) {
        if (isChallengePage) {
          throw KuaishouVerificationRequiredError(
            roomId: roomId,
            sessionKey: transport.sessionKey,
            cause: e,
          );
        }
        throw CoreError(
          '快手 Cookie 握手被服务端拒绝',
          statusCode: statusCode,
          kind: CoreErrorKind.http,
          cause: e,
        );
      }
      // Ordinary transport failures may fall back to the caller-provided
      // cookie, but only while this is still the current account session.
      transport.cookieObj = _parseCookieHeader(transport.customCookie);
      transport.cookie = _formatCookieHeader(transport.cookieObj);
      return null;
    }
  }

  Future<_KuaishouWebsocketInfo> _getWebsocketInfo({
    required String roomId,
    required String liveStreamId,
    required _KuaishouAccountTransport transport,
  }) {
    return coordinator.schedule(
      priority: KuaishouRequestPriority.danmakuCredential,
      key: KuaishouRequestTrace._credentialRequestKey(
          '${transport.cacheNamespace}:websocket_info:$liveStreamId'),
      logLabel: _maskRoomId(roomId),
      scopeId: KuaishouRequestTrace.scopeId,
      timeout: const Duration(seconds: 5),
      task: () {
        _ensureTransportAvailable(
          transport,
          KuaishouRequestSource.danmakuCredential,
        );
        return _fetchWebsocketInfo(
          roomId: roomId,
          liveStreamId: liveStreamId,
          transport: transport,
        );
      },
    );
  }

  Future<_KuaishouWebsocketInfo> _fetchWebsocketInfo({
    required String roomId,
    required String liveStreamId,
    required _KuaishouAccountTransport transport,
  }) async {
    final sessionEpoch = transport.epoch;
    final requestHeaders = _headersWithCookieFor(transport);
    final requestCookieHeader = requestHeaders['cookie']?.toString() ?? '';
    try {
      final kww = resolveServerKww(
        _currentCookieHeaderFor(transport),
        transport.customKww,
      );
      final result = await HttpClient.instance.getJson(
        "https://live.kuaishou.com/live_api/liveroom/websocketinfo",
        queryParameters: {"liveStreamId": liveStreamId},
        header: {
          ...requestHeaders,
          if (kww.isNotEmpty) 'Kww': kww,
          'accept': 'application/json, text/plain, */*',
          'referer': 'https://live.kuaishou.com/u/$roomId',
          'Sec-Fetch-Dest': 'empty',
          'Sec-Fetch-Mode': 'cors',
        },
        timeout: const Duration(seconds: 5),
      );
      _ensureCurrentSession(transport, sessionEpoch);
      final data = result is Map ? result['data'] : null;
      if ((result is Map && _hasRateLimitError(result)) ||
          (data is Map && _hasRateLimitError(data))) {
        throw CoreError('快手弹幕请求过快，请稍后重试',
            statusCode: 429, kind: CoreErrorKind.http);
      }

      if (data is! Map) {
        CoreLog.i(
          '[ks-danmaku] websocket_info empty room=${_maskRoomId(roomId)} '
          'reason=missing_data',
        );
        return _KuaishouWebsocketInfo.empty();
      }
      final urls = _extractWebsocketUrls(<dynamic>[data]);
      final token = _extractDanmakuToken(<dynamic>[data]);
      if (token.isNotEmpty && urls.isNotEmpty) {
        _recordEndpointSuccess('websocket_info', transport, sessionEpoch);
      } else {
        final keys = data.keys.map((key) => key.toString()).take(20).join(',');
        final responseText = jsonEncode(data);
        CoreLog.i(
          '[ks-danmaku] websocket_info empty room=${_maskRoomId(roomId)} '
          'token=${token.isNotEmpty} urls=${urls.length} '
          'rateLimit=${looksLikeExplicitRateLimitText(responseText)} '
          'challenge=${looksLikeChallengePage(responseText)} keys=$keys',
        );
      }
      return _KuaishouWebsocketInfo(
        token: token,
        websocketUrls: urls,
      );
    } catch (e) {
      if (sessionEpoch != transport.epoch) {
        throw KuaishouSessionResetError('快手 Cookie 会话已重置');
      }
      // 冷却/探针拒绝原样上抛（同 room_page / cookie_handshake）。
      if (e is KuaishouCooldownError || e is KuaishouRequestCanceledError) {
        rethrow;
      }
      final statusCode = e is CoreError
          ? e.statusCode
          : (e is DioException ? e.response?.statusCode ?? 0 : 0);
      _classifyAndMaybeCooldown(
        statusCode,
        e,
        endpoint: 'websocket_info',
        transport: transport,
        sessionEpoch: sessionEpoch,
        cookieHeader: requestCookieHeader,
      );
      if (statusCode == 403 || statusCode == 429) {
        rethrow;
      }
      return _KuaishouWebsocketInfo.empty();
    }
  }

  // ==================== DID 注册 ====================

  Future<void> _registerDid({
    required _KuaishouAccountTransport transport,
    required int sessionEpoch,
    String? categoryId,
    String? categoryName,
  }) async {
    if (sessionEpoch != transport.epoch) return;
    var did = transport.cookieObj['did'];
    if (did == null || did.isEmpty) return;
    if (transport.didReportAttempted) return;
    transport.didReportAttempted = true;
    if (sessionEpoch != transport.epoch) return;
    try {
      await coordinator.schedule<void>(
        priority: KuaishouRequestPriority.did,
        key: '${transport.cacheNamespace}:did_register',
        logLabel: 'did',
        scopeId: 'kuaishou:did',
        task: () async {
          _ensureTransportAvailable(transport, KuaishouRequestSource.userEnter);
          final stopwatch = Stopwatch()..start();
          await HttpClient.instance.postJson(
            'https://log-sdk.ksapisrv.com/rest/wd/common/log/collect/misc2?v=3.9.49&kpn=KS_GAME_LIVE_PC',
            header: _headers,
            data: _buildMisc2Data(
              did,
              categoryId: categoryId,
              categoryName: categoryName,
            ),
          );
          CoreLog.i(
            '[ks-request] done endpoint=did_register '
            'ms=${stopwatch.elapsedMilliseconds}',
          );
        },
      );
      if (sessionEpoch != transport.epoch) return;
    } catch (_) {
      CoreLog.i('[ks-request] fail endpoint=did_register');
    }
  }

  Map<String, dynamic> _buildMisc2Data(
    String did, {
    String? categoryId,
    String? categoryName,
  }) {
    return {
      'common': {
        'identity_package': {'device_id': did, 'global_id': ''},
        'app_package': {
          'language': 'zh-CN',
          'platform': 10,
          'container': 'WEB',
          'product_name': 'KS_GAME_LIVE_PC',
        },
        'device_package': {
          'os_version': 'NT 10.0',
          'model': 'Windows',
          'ua':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
        'need_encrypt': 'false',
        'network_package': {'type': 3},
        'h5_extra_attr':
            '{"sdk_name":"webLogger","sdk_version":"3.9.49","sdk_bundle":"log.common.js","app_version_name":"","host_product":"","resolution":"1920x1080","screen_with":1920,"screen_height":1080,"device_pixel_ratio":1,"domain":"https://live.kuaishou.com"}',
        'global_attr': '{}',
      },
      'logs': [
        {
          'client_timestamp': DateTime.now().millisecondsSinceEpoch,
          'client_increment_id': math.Random().nextInt(8999) + 1000,
          'session_id': _generateSessionId(),
          'time_zone': 'GMT+08:00',
          'event_package': {
            'task_event': {
              'type': 1,
              'status': 0,
              'operation_type': 1,
              'operation_direction': 0,
              'session_id': _generateSessionId(),
              'url_package': {
                'page': 'GAME_DETAL_PAGE',
                'identity': _generateUuid(),
                'page_type': 2,
                'params': jsonEncode({
                  'game_id': categoryId ?? '',
                  'game_name': categoryName ?? '',
                }),
              },
              'element_package': {},
            },
          },
        },
      ],
    };
  }

  String _generateSessionId() {
    return '${_hex(8)}-${_hex(4)}-${_hex(4)}-${_hex(4)}-${_hex(12)}';
  }

  String _generateUuid() {
    return '${_hex(8)}-${_hex(4)}-${_hex(4)}-${_hex(4)}-${_hex(12)}';
  }

  String _generatePageId() {
    const chars =
        'useandom-26T198340PX75pxJACKVERYMINDBUSHWOLF_GQZbfghjklqvwyzrict';
    final random = math.Random();
    return List.generate(16, (_) => chars[random.nextInt(chars.length)]).join();
  }

  String _hex(int length) {
    const chars = '0123456789abcdef';
    var result = '';
    for (var i = 0; i < length; i++) {
      result += chars[math.Random().nextInt(16)];
    }
    return result;
  }

  // ==================== 工具方法 ====================

  static bool isImageUrl(String url) {
    if (url.isEmpty) return false;
    final lastSegment = url.split('?').first.split('/').last;
    // 无扩展名的 http(s) URL（如快手 live3.static.yximgs.com 实时截图
    // "...~1785822457911~1"）是有效的动态图片，直接可用；
    // 若按"无扩展名"处理会拼出 404 的 .jpg，封面失效。
    if (!lastSegment.contains('.')) {
      return true;
    }
    var ext = lastSegment.split('.').last.toLowerCase();
    return _imageExtensions.contains(ext);
  }

  static int resolveRoomOnline(Map room) {
    int parse(dynamic value) {
      if (value is num) return value.toInt();
      final text = value?.toString().trim().replaceAll(',', '') ?? '';
      if (text.contains('万')) {
        final number = double.tryParse(text.split('万').first);
        if (number != null) return (number * 10000).round();
      }
      return int.tryParse(text) ?? -1;
    }

    final stream = room['liveStream'];
    final count = stream is Map ? parse(stream['watchingCount']) : -1;
    return count >= 0 ? count : parse(room['watchingCount']);
  }

  int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    if (value is double) return value.toInt();
    return 0;
  }

  String _currentCookieHeaderFor(_KuaishouAccountTransport transport) {
    return transport.customCookie.isNotEmpty
        ? _mergeCookie(transport.customCookie, transport.cookie)
        : transport.cookie;
  }

  String _mergeCookie(String baseCookie, String extraCookie) {
    final values = _parseCookieHeader(baseCookie);
    values.addAll(_parseCookieHeader(extraCookie));
    return _formatCookieHeader(values);
  }

  Map<String, String> _parseCookieHeader(String cookie) {
    final result = <String, String>{};
    for (final part in cookie.split(';')) {
      final item = part.trim();
      if (item.isEmpty) {
        continue;
      }
      final index = item.indexOf('=');
      if (index <= 0) {
        continue;
      }
      final key = item.substring(0, index).trim();
      final value = item.substring(index + 1).trim();
      if (key.isNotEmpty && value.isNotEmpty) {
        result[key] = value;
      }
    }
    return result;
  }

  String _formatCookieHeader(Map<String, String> values) {
    return values.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }
}

class _KuaishouWebsocketInfo {
  final String token;
  final List<String> websocketUrls;

  _KuaishouWebsocketInfo({required this.token, required this.websocketUrls});

  factory _KuaishouWebsocketInfo.empty() {
    return _KuaishouWebsocketInfo(token: '', websocketUrls: <String>[]);
  }
}

class _KuaishouSubCategoryPage {
  const _KuaishouSubCategoryPage({
    required this.items,
    required this.hasMore,
  });

  final List<LiveSubCategory> items;
  final bool hasMore;
}

class _KuaishouCategorySnapshot {
  const _KuaishouCategorySnapshot(this.savedAt, this.categories);

  final DateTime savedAt;
  final List<LiveCategory> categories;
}

class _KuaishouPublicJsonResponse {
  const _KuaishouPublicJsonResponse(
    this.data, {
    required this.isAnonymous,
  });

  final dynamic data;
  final bool isAnonymous;
}

class _KuaishouRoomSnapshot {
  const _KuaishouRoomSnapshot(this.detail, this.expiresAt);

  final LiveRoomDetail detail;
  final DateTime expiresAt;
}

class _KuaishouChallengePageException implements Exception {
  const _KuaishouChallengePageException();
}

class _KuaishouCredentialInvalidException implements Exception {
  const _KuaishouCredentialInvalidException();
}

class _KuaishouAccountTransport {
  _KuaishouAccountTransport(this.sessionKey);

  final String sessionKey;
  String customCookie = '';
  String customKww = '';
  String cookie = '';
  Map<String, String> cookieObj = {};
  Dio? sessionDio;
  CookieJar? sessionCookieJar;
  int epoch = 0;
  bool didReportAttempted = false;
  bool hardBlocked = false;
  DateTime? cooldownUntil;
  KuaishouErrorClassification lastErrorClassification =
      KuaishouErrorClassification.none;
  KuaishouAccountHealthEvent? lastHealthEvent;
  final KuaishouCooldownEvidenceTracker cooldownEvidenceTracker =
      KuaishouCooldownEvidenceTracker();

  String get cacheNamespace => 'account:$sessionKey:$epoch';

  void resetCredential({required String cookie, required String kww}) {
    epoch += 1;
    customCookie = cookie;
    customKww = kww;
    this.cookie = '';
    cookieObj = {};
    sessionDio = null;
    sessionCookieJar = null;
    didReportAttempted = false;
    hardBlocked = false;
    cooldownUntil = null;
    lastErrorClassification = KuaishouErrorClassification.none;
    lastHealthEvent = null;
    cooldownEvidenceTracker.reset();
  }
}
