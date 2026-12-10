import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/common/core_cancellation.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/douyu_cookie_helper.dart';
import 'package:simple_live_core/src/danmaku/douyu_danmaku.dart';
import 'package:simple_live_core/src/interface/live_danmaku.dart';
import 'package:simple_live_core/src/interface/live_site.dart';
import 'package:simple_live_core/src/model/live_anchor_item.dart';
import 'package:simple_live_core/src/model/live_category.dart';
import 'package:simple_live_core/src/model/live_message.dart';
import 'package:simple_live_core/src/model/live_play_url.dart';
import 'package:simple_live_core/src/model/live_contribution_rank.dart';
import 'package:simple_live_core/src/model/live_room_item.dart';
import 'package:simple_live_core/src/model/live_search_result.dart';
import 'package:simple_live_core/src/model/live_room_detail.dart';
import 'package:simple_live_core/src/model/live_play_quality.dart';
import 'package:simple_live_core/src/model/live_category_result.dart';
import 'package:html_unescape/html_unescape.dart';

class _DouyuPlayUrlAttempt {
  const _DouyuPlayUrlAttempt.success(
      this.url, this.actualQuality, this.rateOrder)
      : error = null,
        stackTrace = null;

  const _DouyuPlayUrlAttempt.failure(this.error, this.stackTrace)
      : url = '',
        actualQuality = null,
        rateOrder = const [];

  final String url;
  final LivePlayQuality? actualQuality;
  final List<int> rateOrder;
  final Object? error;
  final StackTrace? stackTrace;
}

/// 斗鱼 websec / 取流接口返回的业务错误，带原始错误码，供上层判断能否降级重试。
class _DouyuApiError extends CoreError {
  _DouyuApiError(
    super.message, {
    required this.apiCode,
    super.kind,
  });

  /// 服务端 `error` 字段原值；缺字段时为 null。
  final int? apiCode;

  /// 「登录信息已过期」：看斗鱼本来不需要登录，这个错误可以退回匿名救回来。
  bool get loginExpired =>
      apiCode == 902 ||
      message.contains('登录信息已过期') ||
      message.contains('请重新登录');
}

/// The result of checking whether the current Douyu cookie needs renewal.
enum DouyuCookieRefreshResult {
  unchanged,
  refreshed,
  missingCredentials,
  failed,
  deferred,
}

class _DouyuCookieRefreshOutcome {
  const _DouyuCookieRefreshOutcome(this.generation, this.result);

  final int generation;
  final DouyuCookieRefreshResult result;
}

class _DouyuEncryptionKey {
  const _DouyuEncryptionKey({
    required this.key,
    required this.randStr,
    required this.encTime,
    required this.isSpecial,
    required this.encData,
    required this.expiresAt,
    required this.did,
    required this.cookie,
    required this.withLogin,
  });

  final String key;
  final String randStr;
  final int encTime;
  final bool isSpecial;
  final String encData;
  final DateTime expiresAt;

  /// 这套加密参数是用哪个设备号 + 哪份 cookie 换取的；取流必须原样配套使用，
  /// 否则服务端会认为 enc_data 与请求身份不符。
  final String did;
  final String cookie;

  /// 这套参数是不是拿用户登录 cookie 换的；决定取流再报登录过期时还能不能退回匿名。
  final bool withLogin;
}

class _DouyuRateGroup {
  const _DouyuRateGroup(this.rate, this.name);

  final int rate;
  final String name;
}

class _DouyuRoomStatus {
  const _DouyuRoomStatus({
    required this.state,
    required this.isRecord,
    required this.isLiveStream,
  });

  final LiveStatusState state;
  final bool isRecord;
  final bool isLiveStream;
}

class DouyuSite implements LiveSite {
  static const String _origin = 'https://www.douyu.com';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.43';
  static const Duration _encryptionCacheTtl = Duration(minutes: 5);
  static const int _maxEncryptionEncTime = 4096;
  static const Duration _authRefreshCooldown = Duration(seconds: 60);

  DouyuSite({
    DateTime Function()? clock,
    this.onCookieRefreshed,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// Called after a refreshed cookie has been accepted and stored in memory.
  Future<void> Function(String cookie)? onCookieRefreshed;

  String _cookie = '';
  int _sessionGeneration = 0;

  /// 匿名播放时使用的设备号；首次需要时才生成，之后在本实例内保持稳定。
  ///
  /// 斗鱼官方 H5 每次进房都会新生成一个 32 位十六进制 did，本仓库的搜索接口
  /// 也是这么做的。以前这里写死一个所有安装共用的占位 did，等于让全部用户拿同
  /// 一个设备号请求 websec 接口，一旦被风控按 did 收口就会出现「所有房间一起
  /// 失败」，所以改成随机值。
  String? _anonymousDid;

  String get _deviceDid => _anonymousDid ??= generateRandomString(32);
  _DouyuEncryptionKey? _cachedEncryptionKey;
  int? _cachedEncryptionGeneration;
  Future<_DouyuEncryptionKey>? _encryptionKeyRequest;
  int? _encryptionRequestGeneration;
  Future<_DouyuCookieRefreshOutcome>? _authRefreshRequest;
  int? _authRefreshFailedGeneration;
  DateTime? _authRefreshFailedUntil;

  /// 服务端已判定当前 cookie 的登录信息失效（902）的那个会话代。
  int? _loginRejectedGeneration;
  int _activePlaybackOperations = 0;

  /// Optional authenticated web cookie. Empty preserves anonymous behavior.
  String get cookie => _cookie;

  set cookie(String value) {
    final normalized = DouyuCookieHelper.normalizeInput(value);
    if (normalized == _cookie) return;
    _cookie = normalized;
    _advanceSession();
  }

  void _advanceSession({bool preserveAuthRefresh = false}) {
    _sessionGeneration++;
    _cachedEncryptionKey = null;
    _cachedEncryptionGeneration = null;
    _encryptionKeyRequest = null;
    _encryptionRequestGeneration = null;
    if (!preserveAuthRefresh) {
      _authRefreshRequest = null;
    }
    _authRefreshFailedGeneration = null;
    _authRefreshFailedUntil = null;
    _loginRejectedGeneration = null;
  }

  void _assertSession(int generation) {
    if (generation != _sessionGeneration) {
      throw CoreCancelledError(
        cause: StateError('斗鱼登录态已改变，取消旧会话请求'),
      );
    }
  }

  String _requestCookie(String cookieSnapshot) {
    if (cookieSnapshot.trim().isEmpty) {
      return 'dy_did=$_deviceDid; acf_did=$_deviceDid';
    }
    final parsed = DouyuCookieHelper.parse(cookieSnapshot);
    final hasDid = parsed.keys.any((key) =>
        key.toLowerCase() == 'dy_did' || key.toLowerCase() == 'acf_did');
    if (hasDid) return cookieSnapshot;
    return '$cookieSnapshot; dy_did=$_deviceDid; acf_did=$_deviceDid';
  }

  String _didForCookie(String cookieSnapshot) {
    final parsed = DouyuCookieHelper.parse(cookieSnapshot);
    String valueFor(String name) {
      for (final entry in parsed.entries) {
        if (entry.key.toLowerCase() == name) return entry.value.trim();
      }
      return '';
    }

    return valueFor('dy_did').isNotEmpty
        ? valueFor('dy_did')
        : valueFor('acf_did').isNotEmpty
            ? valueFor('acf_did')
            : _deviceDid;
  }

  Map<String, dynamic> _douyuHeaders(
    String roomId, {
    String? cookieSnapshot,
  }) =>
      {
        'Origin': _origin,
        'Referer': '$_origin/$roomId',
        'User-Agent': _userAgent,
        'Cookie': _requestCookie(cookieSnapshot ?? _cookie),
      };

  Map<String, dynamic> _roomHeaders(String roomId) => _douyuHeaders(roomId);

  @override
  Future<LiveStatusState> getLiveStatusState({required String roomId}) async {
    final roomInfo = await _getRoomInfo(roomId);
    return _parseRoomStatus(roomInfo).state;
  }

  @override
  String id = "douyu";

  @override
  String name = "斗鱼直播";

  @override
  LiveDanmaku getDanmaku() => DouyuDanmaku();

  @override
  Future<List<LiveCategory>> getCategores() async {
    List<LiveCategory> categories = [];
    var result = await HttpClient.instance.getJson(
      "https://m.douyu.com/api/cate/list",
    );
    var subCateList = result["data"]["cate2Info"] as List;
    for (var item in result["data"]["cate1Info"]) {
      var cate1Id = item["cate1Id"];
      var cate1Name = item["cate1Name"];
      List<LiveSubCategory> subCategories = [];
      subCateList.where((x) => x["cate1Id"] == cate1Id).forEach((element) {
        subCategories.add(
          LiveSubCategory(
            pic: element["icon"],
            id: element["cate2Id"].toString(),
            parentId: cate1Id.toString(),
            name: element["cate2Name"].toString(),
          ),
        );
      });
      categories.add(
        LiveCategory(
          id: cate1Id.toString(),
          name: cate1Name.toString(),
          children: subCategories,
        ),
      );
    }
    // 根据ID排序
    categories.sort((a, b) => int.parse(a.id).compareTo(int.parse(b.id)));

    return categories;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(
    LiveSubCategory category, {
    int page = 1,
  }) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/gapi/rkc/directory/mixList/2_${category.id}/$page",
      queryParameters: {},
    );

    var items = <LiveRoomItem>[];
    for (var item in result['data']['rl']) {
      if (item["type"] != 1) {
        continue;
      }
      var roomItem = LiveRoomItem(
        cover: item['rs16'].toString(),
        online: item['ol'],
        roomId: item['rid'].toString(),
        title: item['rn'].toString(),
        userName: item['nn'].toString(),
      );
      items.add(roomItem);
    }
    var hasMore = page < result['data']['pgcnt'];
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualites({
    required LiveRoomDetail detail,
  }) =>
      _trackPlaybackOperation(() async {
        final generation = await _preparePlaybackSession();
        _assertSession(generation);
        final cookieSnapshot = _cookie;
        final encryption = await _getEncryptionKey(
          detail.roomId,
          did: _didForCookie(cookieSnapshot),
          cookieSnapshot: cookieSnapshot,
          generation: generation,
        );
        final result = await _h5PlayWithLoginFallback(
          roomId: detail.roomId,
          rate: -1,
          cdn: '',
          generation: generation,
          encryption: encryption,
        );
        _assertSession(generation);

        final cdns = _readCdnList(result['cdnsWithName']);
        final rateGroups = _readRateGroups(result['multirates']);
        return rateGroups
            .map(
              (group) => LivePlayQuality(
                quality: group.name,
                data: DouyuPlayData(
                  group.rate,
                  cdns,
                  rateOrder: rateGroups.map((item) => item.rate).toList(),
                  rateNames: {
                    for (final item in rateGroups) item.rate: item.name
                  },
                ),
              ),
            )
            .toList(growable: false);
      });

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) =>
      _trackPlaybackOperation(() async {
        final generation = await _preparePlaybackSession();
        _assertSession(generation);
        final cookieSnapshot = _cookie;
        final data = quality.data as DouyuPlayData;
        final encryption = await _getEncryptionKey(
          detail.roomId,
          did: _didForCookie(cookieSnapshot),
          cookieSnapshot: cookieSnapshot,
          generation: generation,
        );

        // CDN 请求并发执行；Future.wait 保留线路原有顺序。
        final attempts = await Future.wait(
          data.cdns.map(
            (cdn) => _getPlayUrlForCdn(
              roomId: detail.roomId,
              cdn: cdn,
              requestedQuality: quality,
              requestedRate: data.rate,
              generation: generation,
              encryption: encryption,
            ),
          ),
        );
        _assertSession(generation);
        final playable =
            attempts.where((attempt) => attempt.url.isNotEmpty).toList();
        if (playable.isEmpty) {
          for (final attempt in attempts) {
            final error = attempt.error;
            final stackTrace = attempt.stackTrace;
            if (error != null && stackTrace != null) {
              Error.throwWithStackTrace(error, stackTrace);
            }
          }
        }
        final selected = _selectActualQuality(playable, data);
        final urls = playable
            .where((attempt) => _sameQuality(attempt.actualQuality, selected))
            .map((attempt) => attempt.url)
            .toList();
        final actualQuality = selected;
        return LivePlayUrl(urls: urls, actualQuality: actualQuality);
      });

  Future<String> getPlayUrl(
    String roomId,
    String args,
    int rate,
    String cdn,
  ) =>
      _trackPlaybackOperation(() async {
        // Kept as a public compatibility method; current signing uses the cached
        // encryption key and does not consume expired room-detail script data.
        final generation = await _preparePlaybackSession();
        _assertSession(generation);
        final cookieSnapshot = _cookie;
        final encryption = await _getEncryptionKey(
          roomId,
          did: _didForCookie(cookieSnapshot),
          cookieSnapshot: cookieSnapshot,
          generation: generation,
        );
        // 取流要和加密参数用同一个设备号，did/cookie 都从 encryption 上取。
        final result = await _h5PlayWithLoginFallback(
          roomId: roomId,
          rate: rate,
          cdn: cdn,
          generation: generation,
          encryption: encryption,
        );
        _assertSession(generation);
        final url = _readStreamUrl(result);
        if (url == null) {
          throw CoreError('斗鱼取流响应缺少可播放地址', kind: CoreErrorKind.response);
        }
        return url;
      });

  Future<T> _trackPlaybackOperation<T>(Future<T> Function() operation) async {
    _activePlaybackOperations++;
    try {
      return await operation();
    } finally {
      _activePlaybackOperations--;
    }
  }

  Future<int> _preparePlaybackSession() async {
    final generation = _sessionGeneration;
    final pending = _authRefreshRequest;
    if (pending != null) {
      final outcome = await pending;
      _assertSession(outcome.generation);
      return outcome.generation;
    }

    if (!DouyuCookieHelper.needsRefresh(_cookie, _clock())) {
      _assertSession(generation);
      return generation;
    }
    final outcome = await _refreshCookieIfNeeded();
    _assertSession(outcome.generation);
    return outcome.generation;
  }

  /// Renews an expired cookie, or one expiring within [refreshAhead].
  ///
  /// A proactive check waits for an existing renewal, but defers starting a
  /// new one while a playback request is using the current session.
  Future<DouyuCookieRefreshResult> refreshCookieIfNeeded({
    Duration refreshAhead = Duration.zero,
    bool proactive = false,
  }) async =>
      (await _refreshCookieIfNeeded(
        refreshAhead: refreshAhead,
        proactive: proactive,
      ))
          .result;

  Future<_DouyuCookieRefreshOutcome> _refreshCookieIfNeeded({
    Duration refreshAhead = Duration.zero,
    bool proactive = false,
  }) async {
    final generation = _sessionGeneration;
    final cookieSnapshot = _cookie;
    if (cookieSnapshot.trim().isEmpty) {
      return _DouyuCookieRefreshOutcome(
        generation,
        DouyuCookieRefreshResult.unchanged,
      );
    }

    final pending = _authRefreshRequest;
    if (pending != null) {
      return pending;
    }

    final expiry = DouyuCookieHelper.jwtExpiresAt(cookieSnapshot);
    if (expiry != null && expiry.isAfter(_clock().add(refreshAhead))) {
      return _DouyuCookieRefreshOutcome(
        generation,
        DouyuCookieRefreshResult.unchanged,
      );
    }

    if (_authRefreshFailedGeneration == generation &&
        _authRefreshFailedUntil != null &&
        _clock().isBefore(_authRefreshFailedUntil!)) {
      return _DouyuCookieRefreshOutcome(
        generation,
        DouyuCookieRefreshResult.failed,
      );
    }

    final cookieFields = DouyuCookieHelper.parse(cookieSnapshot);
    String field(String name) {
      for (final entry in cookieFields.entries) {
        if (entry.key.toLowerCase() == name) return entry.value.trim();
      }
      return '';
    }

    final did = field('dy_did').isNotEmpty ? field('dy_did') : field('acf_did');
    final ltp0 = field('ltp0');
    if (did.isEmpty || ltp0.isEmpty) {
      return _DouyuCookieRefreshOutcome(
        generation,
        DouyuCookieRefreshResult.missingCredentials,
      );
    }

    if (proactive && _activePlaybackOperations > 0) {
      return _DouyuCookieRefreshOutcome(
        generation,
        DouyuCookieRefreshResult.deferred,
      );
    }

    final future = _refreshCookie(
      generation: generation,
      cookieSnapshot: cookieSnapshot,
      did: did,
      ltp0: ltp0,
    );
    _authRefreshRequest = future;
    try {
      return await future;
    } finally {
      if (identical(_authRefreshRequest, future)) {
        _authRefreshRequest = null;
      }
    }
  }

  Future<_DouyuCookieRefreshOutcome> _refreshCookie({
    required int generation,
    required String cookieSnapshot,
    required String did,
    required String ltp0,
  }) async {
    try {
      final timestamp = _clock().millisecondsSinceEpoch.toString();
      final response = await HttpClient.instance.dio.get<dynamic>(
        'https://passport.douyu.com/lapi/passport/iframe/safeAuth',
        queryParameters: {
          'client_id': '1',
          't': timestamp,
          '_': timestamp,
          'callback': 'axiosJsonpCallback',
        },
        options: Options(
          headers: _douyuHeaders(
            '',
            cookieSnapshot: 'dy_did=$did; LTP0=$ltp0',
          ),
          extra: const {'redactResponse': true},
        ),
      );
      _assertSession(generation);

      final setCookies = response.headers['set-cookie'] ?? const <String>[];
      if (!_setCookieHasJwt(setCookies)) {
        throw const FormatException('safeAuth 未返回 JWT Cookie');
      }
      final refreshedCookie = DouyuCookieHelper.mergeSetCookie(
        cookieSnapshot,
        setCookies,
        _clock(),
      );
      final jwtExpiry = DouyuCookieHelper.jwtExpiresAt(refreshedCookie);
      if (jwtExpiry == null || !jwtExpiry.isAfter(_clock())) {
        throw const FormatException('safeAuth 未返回仍有效的 JWT');
      }

      _cookie = DouyuCookieHelper.normalizeInput(refreshedCookie);
      _advanceSession(preserveAuthRefresh: true);
      final refreshedGeneration = _sessionGeneration;
      try {
        await onCookieRefreshed?.call(_cookie);
      } catch (_) {
        // Playback remains usable when persistence reports an error. The
        // account callback still receives the refreshed in-memory value.
      }
      _assertSession(refreshedGeneration);
      return _DouyuCookieRefreshOutcome(
        refreshedGeneration,
        DouyuCookieRefreshResult.refreshed,
      );
    } catch (error) {
      if (generation != _sessionGeneration) {
        throw CoreCancelledError(cause: error);
      }
      _authRefreshFailedGeneration = generation;
      _authRefreshFailedUntil = _clock().add(_authRefreshCooldown);
      return _DouyuCookieRefreshOutcome(
        generation,
        DouyuCookieRefreshResult.failed,
      );
    }
  }

  bool _setCookieHasJwt(List<String> setCookies) {
    for (final header in setCookies) {
      final cookiePair = header.split(';').first.trim();
      final separator = cookiePair.indexOf('=');
      if (separator > 0 &&
          cookiePair.substring(0, separator).trim().toLowerCase() ==
              'acf_jwt_token') {
        return true;
      }
    }
    return false;
  }

  Future<_DouyuEncryptionKey> _getEncryptionKey(
    String roomId, {
    required String did,
    required String cookieSnapshot,
    required int generation,
  }) async {
    _assertSession(generation);
    final cached = _usableCachedEncryption(did, cookieSnapshot, generation);
    if (cached != null) {
      return cached;
    }

    final pending = _encryptionKeyRequest;
    if (pending != null && _encryptionRequestGeneration == generation) {
      return pending;
    }

    final future = _loadEncryptionKey(
      roomId,
      did: did,
      cookieSnapshot: cookieSnapshot,
      generation: generation,
    );
    _encryptionKeyRequest = future;
    _encryptionRequestGeneration = generation;
    try {
      return await future;
    } finally {
      if (identical(_encryptionKeyRequest, future)) {
        _encryptionKeyRequest = null;
        _encryptionRequestGeneration = null;
      }
    }
  }

  Future<_DouyuEncryptionKey> _loadEncryptionKey(
    String roomId, {
    required String did,
    required String cookieSnapshot,
    required int generation,
  }) async {
    final authenticated = _isLoginCookie(cookieSnapshot);
    // 看斗鱼本来不需要登录。存着的登录 cookie 被服务端判为失效（902）时应该退回匿名
    // 继续播，而不是让整个房间报错。命中的会话代记下来，cookie 一改就清，省得每进
    // 一个房间都先撞一次 902。
    if (authenticated && _loginRejectedGeneration == generation) {
      return _fetchAnonymousEncryptionKey(roomId, generation: generation);
    }
    // did 是本实例自己生成的时候，服务端按设备号收口过一次，换一个再试一次就能
    // 绕开；用的是用户登录 cookie 里的 did，就不擅自替换。
    final canRotateDid = !authenticated && did == _anonymousDid;
    var attemptDid = did;
    for (var attempt = 0;; attempt++) {
      try {
        return await _fetchEncryptionKey(
          roomId,
          did: attemptDid,
          cookieSnapshot: cookieSnapshot,
          generation: generation,
        );
      } on _DouyuApiError catch (error) {
        if (authenticated && error.loginExpired) {
          _loginRejectedGeneration = generation;
          return _fetchAnonymousEncryptionKey(roomId, generation: generation);
        }
        if (!canRotateDid ||
            attempt != 0 ||
            error.kind != CoreErrorKind.response) {
          rethrow;
        }
        _anonymousDid = generateRandomString(32);
        attemptDid = _anonymousDid!;
      }
    }
  }

  /// 缓存里的加密参数只有在「同一会话代 + 同一设备号 + 同一份 cookie」下才可复用，
  /// 换了身份还复用会让取流签名和 enc_data 配错对。
  _DouyuEncryptionKey? _usableCachedEncryption(
    String did,
    String cookieSnapshot,
    int generation,
  ) {
    final cached = _cachedEncryptionKey;
    if (_cachedEncryptionGeneration != generation || cached == null) {
      return null;
    }
    if (cached.did != did || cached.cookie != cookieSnapshot) return null;
    if (!_clock().isBefore(cached.expiresAt)) return null;
    return cached;
  }

  Future<_DouyuEncryptionKey> _fetchAnonymousEncryptionKey(
    String roomId, {
    required int generation,
  }) async {
    final did = _deviceDid;
    final cookieSnapshot = 'dy_did=$did; acf_did=$did';
    // 这里不能走 _getEncryptionKey：那次请求正是当前正在跑的这一次，重新进来会撞上
    // 自己的合流 future 而永久等待。只复用缓存，不注册新请求。
    final cached = _usableCachedEncryption(did, cookieSnapshot, generation);
    if (cached != null) return cached;
    return _fetchEncryptionKey(
      roomId,
      did: did,
      cookieSnapshot: cookieSnapshot,
      generation: generation,
    );
  }

  /// 匿名请求的 cookie 里只有设备号，据此区分「带登录态请求」和「匿名请求」——
  /// 两者都不是空 cookie，不能直接拿空不空来判断。
  static bool _isLoginCookie(String cookieSnapshot) {
    final fields = DouyuCookieHelper.parse(cookieSnapshot);
    for (final key in fields.keys) {
      final name = key.toLowerCase();
      if (name != 'dy_did' && name != 'acf_did') return true;
    }
    return false;
  }

  Future<_DouyuEncryptionKey> _fetchEncryptionKey(
    String roomId, {
    required String did,
    required String cookieSnapshot,
    required int generation,
  }) async {
    final response = await HttpClient.instance.getJson(
      '$_origin/wgapi/livenc/liveweb/websec/getEncryption',
      queryParameters: {'did': did},
      header: _douyuHeaders(roomId, cookieSnapshot: cookieSnapshot),
      redactResponse: true,
    );
    _assertSession(generation);
    if (response is! Map) {
      throw CoreError('斗鱼加密参数响应格式错误', kind: CoreErrorKind.response);
    }
    if (_asInt(response['error']) != 0) {
      throw _apiFailure('斗鱼加密参数', response);
    }
    if (response['data'] is! Map) {
      throw CoreError('斗鱼加密参数响应格式错误', kind: CoreErrorKind.response);
    }
    final data = response['data'] as Map;
    final key = data['key']?.toString() ?? '';
    final randStr = data['rand_str']?.toString() ?? '';
    final encData = data['enc_data']?.toString() ?? '';
    final encTime = int.tryParse(data['enc_time']?.toString() ?? '');
    final expireAt = int.tryParse(data['expire_at']?.toString() ?? '');
    if (key.isEmpty ||
        randStr.isEmpty ||
        encData.isEmpty ||
        encTime == null ||
        encTime < 1 ||
        encTime > _maxEncryptionEncTime ||
        expireAt == null ||
        expireAt <= 0 ||
        expireAt > 8640000000000) {
      throw CoreError('斗鱼加密参数缺失', kind: CoreErrorKind.response);
    }

    final now = _clock();
    final serverExpiry = DateTime.fromMillisecondsSinceEpoch(expireAt * 1000);
    final localExpiry = now.add(_encryptionCacheTtl);
    final expiresAt =
        serverExpiry.isBefore(localExpiry) ? serverExpiry : localExpiry;
    if (!expiresAt.isAfter(now)) {
      throw CoreError('斗鱼加密参数已过期', kind: CoreErrorKind.response);
    }
    final encryption = _DouyuEncryptionKey(
      key: key,
      randStr: randStr,
      encTime: encTime,
      isSpecial: _asInt(data['is_special']) == 1,
      encData: encData,
      expiresAt: expiresAt,
      did: did,
      cookie: cookieSnapshot,
      withLogin: _isLoginCookie(cookieSnapshot),
    );
    _assertSession(generation);
    _cachedEncryptionKey = encryption;
    _cachedEncryptionGeneration = generation;
    return encryption;
  }

  String _signedBody({
    required String roomId,
    required String did,
    required int rate,
    required String cdn,
    required _DouyuEncryptionKey encryption,
  }) {
    final timestamp = (_clock().millisecondsSinceEpoch ~/ 1000).toString();
    var secret = encryption.randStr;
    for (var i = 0; i < encryption.encTime; i++) {
      secret = md5.convert(utf8.encode('$secret${encryption.key}')).toString();
    }
    final salt = encryption.isSpecial ? '' : '$roomId$timestamp';
    final auth =
        md5.convert(utf8.encode('$secret${encryption.key}$salt')).toString();
    return Uri(
      queryParameters: {
        'enc_data': encryption.encData,
        'tt': timestamp,
        'did': did,
        'auth': auth,
        'cdn': cdn,
        'ver': 'Douyu_new',
        'rate': '$rate',
        'hevc': '0',
        'ive': '0',
        'fa': '0',
      },
    ).query;
  }

  Future<Map> _requestH5Play({
    required String roomId,
    required int rate,
    required String cdn,
    required String did,
    required String cookieSnapshot,
    required int generation,
    required _DouyuEncryptionKey encryption,
  }) async {
    final body = _signedBody(
      roomId: roomId,
      did: did,
      rate: rate,
      cdn: cdn,
      encryption: encryption,
    );
    final response = await HttpClient.instance.postJson(
      '$_origin/lapi/live/getH5PlayV1/$roomId',
      data: body,
      header: _douyuHeaders(roomId, cookieSnapshot: cookieSnapshot),
      formUrlEncoded: true,
    );
    _assertSession(generation);
    if (response is! Map) {
      throw CoreError('斗鱼取流响应格式错误', kind: CoreErrorKind.response);
    }
    if (_asInt(response['error']) != 0) {
      throw _apiFailure('斗鱼取流', response);
    }
    if (response['data'] is! Map) {
      throw CoreError('斗鱼取流响应格式错误', kind: CoreErrorKind.response);
    }
    return response['data'] as Map;
  }

  /// 取流；有些房间是在这一步才判定登录失效，所以就地退回匿名再试一次。
  ///
  /// did / cookie 一律跟着 [encryption] 走，避免签名和加密参数配错对。
  Future<Map> _h5PlayWithLoginFallback({
    required String roomId,
    required int rate,
    required String cdn,
    required int generation,
    required _DouyuEncryptionKey encryption,
  }) async {
    try {
      return await _requestH5Play(
        roomId: roomId,
        rate: rate,
        cdn: cdn,
        did: encryption.did,
        cookieSnapshot: encryption.cookie,
        generation: generation,
        encryption: encryption,
      );
    } on _DouyuApiError catch (error) {
      if (!encryption.withLogin || !error.loginExpired) rethrow;
      _loginRejectedGeneration = generation;
      final anonymous =
          await _fetchAnonymousEncryptionKey(roomId, generation: generation);
      return _requestH5Play(
        roomId: roomId,
        rate: rate,
        cdn: cdn,
        did: anonymous.did,
        cookieSnapshot: anonymous.cookie,
        generation: generation,
        encryption: anonymous,
      );
    }
  }

  Future<_DouyuPlayUrlAttempt> _getPlayUrlForCdn({
    required String roomId,
    required String cdn,
    required LivePlayQuality requestedQuality,
    required int requestedRate,
    required int generation,
    required _DouyuEncryptionKey encryption,
  }) async {
    try {
      final response = await _h5PlayWithLoginFallback(
        roomId: roomId,
        rate: requestedRate,
        cdn: cdn,
        generation: generation,
        encryption: encryption,
      );
      final url = _readStreamUrl(response);
      if (url == null) {
        throw CoreError('斗鱼取流响应缺少可播放地址', kind: CoreErrorKind.response);
      }
      final groups = _readRateGroups(response['multirates']);
      final rateOrder =
          groups.map((group) => group.rate).toList(growable: false);
      final actualRate = _asInt(response['rate']);
      final group = actualRate == null
          ? null
          : _findRateGroup(groups, actualRate) ??
              _groupFromRequestedData(requestedQuality, actualRate);
      return _DouyuPlayUrlAttempt.success(
        url,
        group == null
            ? _unknownQuality()
            : _qualityForGroup(group, requestedQuality.data),
        rateOrder,
      );
    } catch (error, stackTrace) {
      return _DouyuPlayUrlAttempt.failure(error, stackTrace);
    }
  }

  _DouyuRateGroup? _groupFromRequestedData(
    LivePlayQuality requestedQuality,
    int rate,
  ) {
    final data = requestedQuality.data;
    if (data is! DouyuPlayData) return null;
    final name = data.rateNames[rate] ??
        (data.rate == rate ? requestedQuality.quality : null);
    return name == null || name.isEmpty ? null : _DouyuRateGroup(rate, name);
  }

  _DouyuRateGroup? _findRateGroup(List<_DouyuRateGroup> groups, int rate) {
    for (final group in groups) {
      if (group.rate == rate) return group;
    }
    return null;
  }

  LivePlayQuality _qualityForGroup(
      _DouyuRateGroup group, dynamic requestedData) {
    final data = requestedData is DouyuPlayData ? requestedData : null;
    return LivePlayQuality(
      quality: group.name,
      data: DouyuPlayData(
        group.rate,
        data?.cdns ?? const <String>[],
        rateOrder: data?.rateOrder ?? const [],
        rateNames: data?.rateNames ?? const {},
      ),
    );
  }

  LivePlayQuality _unknownQuality() =>
      LivePlayQuality(quality: '清晰度未确认', data: null);

  LivePlayQuality _selectActualQuality(
    List<_DouyuPlayUrlAttempt> playable,
    DouyuPlayData requestedData,
  ) {
    final byRate = <int, LivePlayQuality>{};
    for (final attempt in playable) {
      final quality = attempt.actualQuality;
      final data = quality?.data;
      if (quality != null && data is DouyuPlayData) {
        byRate.putIfAbsent(data.rate, () => quality);
      }
    }
    if (byRate.containsKey(requestedData.rate)) {
      return byRate[requestedData.rate]!;
    }
    final order = requestedData.rateOrder.isNotEmpty
        ? requestedData.rateOrder
        : playable.expand((attempt) => attempt.rateOrder).toList();
    for (final rate in order) {
      final quality = byRate[rate];
      if (quality != null) return quality;
    }
    if (byRate.isNotEmpty) return byRate.values.first;
    return _unknownQuality();
  }

  bool _sameQuality(LivePlayQuality? quality, LivePlayQuality selected) {
    final actualData = quality?.data;
    final selectedData = selected.data;
    if (actualData is DouyuPlayData && selectedData is DouyuPlayData) {
      return actualData.rate == selectedData.rate;
    }
    return actualData == null && selectedData == null;
  }

  int? _asInt(dynamic value) => value is int ? value : int.tryParse('$value');

  /// 把服务端返回的错误码/错误文案拼进提示，让一次真机报错自带证据。
  ///
  /// 以前这里不分原因只抛固定文案「斗鱼XX请求失败」，用户反馈时无法区分是服务端
  /// 业务错误码、缺 error 字段，还是边缘节点返回了别的载荷，只能靠猜。
  _DouyuApiError _apiFailure(String stage, Map response) {
    final error = _asInt(response['error']);
    final msg = response['msg']?.toString().trim() ??
        response['message']?.toString().trim() ??
        '';
    final redirect = response['redirect_url']?.toString().trim() ?? '';
    final reason = error == null
        ? '响应缺少error字段'
        : (msg.isEmpty ? '错误码$error' : '错误码$error:$msg');
    final suffix = redirect.isEmpty ? '' : '(跳转$redirect)';
    return _DouyuApiError(
      '$stage请求失败:$reason$suffix',
      kind: CoreErrorKind.response,
      apiCode: error,
    );
  }

  List<_DouyuRateGroup> _readRateGroups(dynamic value) {
    if (value is! List) return const [];
    final groups = <_DouyuRateGroup>[];
    for (final item in value) {
      if (item is! Map) continue;
      final rate = _asInt(item['rate']);
      final name = item['name']?.toString().trim() ?? '';
      if (rate == null || name.isEmpty) continue;
      groups.add(_DouyuRateGroup(rate, name));
    }
    return groups;
  }

  List<String> _readCdnList(dynamic value) {
    if (value is! List) return const [];
    final cdns = <String>[];
    for (final item in value) {
      if (item is! Map) continue;
      final cdn = item['cdn']?.toString().trim() ?? '';
      if (cdn.isNotEmpty) cdns.add(cdn);
    }
    // scdn 常作为备用线路，放到稳定顺序的末尾。
    final preferred = cdns.where((cdn) => !cdn.startsWith('scdn'));
    final secondary = cdns.where((cdn) => cdn.startsWith('scdn'));
    return [...preferred, ...secondary];
  }

  String? _readStreamUrl(Map data) {
    final baseUrl = data['rtmp_url']?.toString().trim() ?? '';
    final streamName =
        HtmlUnescape().convert(data['rtmp_live']?.toString() ?? '').trim();
    if (baseUrl.isEmpty || streamName.isEmpty) return null;
    return '${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/$streamName';
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/weblist/apinc/allpage/6/$page",
      queryParameters: {},
    );

    var items = <LiveRoomItem>[];
    for (var item in result['data']['rl']) {
      if (item["type"] != 1) {
        continue;
      }
      var roomItem = LiveRoomItem(
        cover: item['rs16'].toString(),
        online: item['ol'],
        roomId: item['rid'].toString(),
        title: item['rn'].toString(),
        userName: item['nn'].toString(),
      );
      items.add(roomItem);
    }
    var hasMore = page < result['data']['pgcnt'];
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    final roomInfo = await _getRoomInfo(roomId);
    final canonicalRoomId = roomInfo["room_id"].toString().trim();
    final roomStatus = _parseRoomStatus(roomInfo);
    final roomBizAll = roomInfo["room_biz_all"];
    if (roomBizAll is! Map) {
      throw CoreError("斗鱼房间详情响应格式错误", kind: CoreErrorKind.response);
    }

    final h5RoomInfo = await HttpClient.instance.getJson(
      "https://www.douyu.com/swf_api/h5room/$canonicalRoomId",
      queryParameters: {},
      header: _roomHeaders(canonicalRoomId),
    );
    if (h5RoomInfo is! Map ||
        (h5RoomInfo["data"] != null && h5RoomInfo["data"] is! Map)) {
      throw CoreError("斗鱼房间详情响应格式错误", kind: CoreErrorKind.response);
    }
    final h5Data = h5RoomInfo["data"] as Map?;
    final showTime = h5Data?["show_time"]?.toString();

    return LiveRoomDetail(
      cover: roomInfo["room_pic"].toString(),
      online: int.tryParse(roomBizAll["hot"].toString()) ?? 0,
      roomId: canonicalRoomId,
      title: roomInfo["room_name"].toString(),
      userName: roomInfo["owner_name"].toString(),
      userAvatar: roomInfo["owner_avatar"].toString(),
      introduction: roomInfo["show_details"].toString(),
      notice: "",
      status: roomStatus.isLiveStream,
      liveStatusState: roomStatus.state,
      danmakuData: canonicalRoomId,
      data: "",
      url: "https://www.douyu.com/$roomId",
      isRecord: roomStatus.isRecord,
      showTime: showTime,
      categoryId: roomInfo["cate2Id"]?.toString() ??
          roomInfo["cate_id"]?.toString() ??
          roomInfo["cid1"]?.toString(),
      categoryName: roomInfo["cate2Name"]?.toString() ??
          roomInfo["game_name"]?.toString() ??
          roomInfo["cate_name"]?.toString(),
      categoryParentId:
          roomInfo["cate1Id"]?.toString() ?? roomInfo["cid2"]?.toString(),
      categoryParentName: roomInfo["cate1Name"]?.toString() ??
          roomInfo["parent_cate_name"]?.toString(),
      categoryPic: roomInfo["game_icon"]?.toString() ??
          roomInfo["game_icon_url"]?.toString(),
    );
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    var did = generateRandomString(32);
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/search/api/searchShow",
      queryParameters: {"kw": keyword, "page": page, "pageSize": 20},
      header: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.51',
        'referer': 'https://www.douyu.com/search/',
        'Cookie': 'dy_did=$did;acf_did=$did',
      },
      cancellation: cancellation,
    );
    try {
      if (result is! Map) {
        throw CoreError("斗鱼搜索房间响应格式错误", kind: CoreErrorKind.response);
      }
      if (result['error'] != 0) {
        throw CoreError(
          result['msg']?.toString() ?? '斗鱼直播间搜索失败',
          kind: CoreErrorKind.search,
        );
      }
      final data = result['data'];
      final rawItems = data is Map ? data['relateShow'] : null;
      if (rawItems is! List) {
        throw CoreError("斗鱼搜索房间响应格式错误", kind: CoreErrorKind.response);
      }
      var items = <LiveRoomItem>[];
      for (var item in rawItems) {
        if (item is! Map) {
          throw CoreError("斗鱼搜索房间响应格式错误", kind: CoreErrorKind.response);
        }
        final roomId = item["rid"]?.toString().trim() ?? "";
        if (roomId.isEmpty || roomId == "null") {
          throw CoreError("斗鱼搜索房间缺少 rid", kind: CoreErrorKind.response);
        }
        var roomItem = LiveRoomItem(
          roomId: roomId,
          title: item["roomName"]?.toString() ?? "",
          cover: item["roomSrc"]?.toString() ?? "",
          userName: item["nickName"]?.toString() ?? "",
          online: parseHotNum(item["hot"].toString()),
        );
        items.add(roomItem);
      }
      final hasMore = rawItems.length == 20;
      return LiveSearchRoomResult(
        hasMore: hasMore,
        items: items,
        metadata: LiveSearchMetadata(
          continuation:
              hasMore ? SearchContinuation.more : SearchContinuation.done,
          origin: SearchOrigin.native,
        ),
      );
    } on CoreCancelledError {
      rethrow;
    } on CoreError {
      rethrow;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        CoreError(
          "斗鱼搜索房间响应解析失败",
          kind: CoreErrorKind.response,
          cause: error,
        ),
        stackTrace,
      );
    }
  }

  Future<Map> _getRoomInfo(String roomId) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/betard/$roomId",
      queryParameters: {},
      header: {
        if (cookie.trim().isNotEmpty) 'Cookie': cookie.trim(),
        'referer': 'https://www.douyu.com/$roomId',
        'user-agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.43',
      },
    );
    dynamic decoded = result;
    if (result is String) {
      try {
        decoded = json.decode(result);
      } on FormatException catch (error) {
        throw CoreError(
          "斗鱼房间信息响应格式错误",
          kind: CoreErrorKind.response,
          cause: error,
        );
      }
    }
    if (decoded is! Map || decoded["room"] is! Map) {
      throw CoreError("斗鱼房间信息响应格式错误", kind: CoreErrorKind.response);
    }

    final roomInfo = decoded["room"] as Map;
    final canonicalRoomId = roomInfo["room_id"]?.toString().trim() ?? "";
    final numericRoomId = int.tryParse(canonicalRoomId);
    if (!RegExp(r'^\d+$').hasMatch(canonicalRoomId) ||
        numericRoomId == null ||
        numericRoomId <= 0) {
      throw CoreError("斗鱼房间信息缺少有效房间号", kind: CoreErrorKind.response);
    }
    return roomInfo;
  }

  _DouyuRoomStatus _parseRoomStatus(Map roomInfo) {
    final showStatus = _parseIntegerFlag(roomInfo["show_status"]);
    final videoLoop = _parseIntegerFlag(roomInfo["videoLoop"]);
    final isRecord = videoLoop == 1;
    final state = isRecord || showStatus == 1
        ? LiveStatusState.live
        : showStatus == 2 && videoLoop == 0
            ? LiveStatusState.offline
            : LiveStatusState.unknown;
    return _DouyuRoomStatus(
      state: state,
      isRecord: isRecord,
      isLiveStream: showStatus == 1 && !isRecord,
    );
  }

  int? _parseIntegerFlag(dynamic value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  //生成指定长度的16进制随机字符串
  String generateRandomString(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(16));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item.toRadixString(16));
    }
    return stringBuffer.toString();
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    var did = generateRandomString(32);
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/search/api/searchUser",
      queryParameters: {
        "kw": keyword,
        "page": page,
        "pageSize": 20,
        "filterType": 1,
      },
      header: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.51',
        'referer': 'https://www.douyu.com/search/',
        'Cookie': 'dy_did=$did;acf_did=$did',
      },
      cancellation: cancellation,
    );

    try {
      if (result is! Map) {
        throw CoreError("斗鱼搜索主播响应格式错误", kind: CoreErrorKind.response);
      }
      if (result['error'] != 0) {
        throw CoreError(
          result['msg']?.toString() ?? '斗鱼主播搜索失败',
          kind: CoreErrorKind.search,
        );
      }
      final data = result['data'];
      final rawItems = data is Map ? data['relateUser'] : null;
      if (rawItems is! List) {
        throw CoreError("斗鱼搜索主播响应格式错误", kind: CoreErrorKind.response);
      }
      var items = <LiveAnchorItem>[];
      for (var item in rawItems) {
        if (item is! Map || item["anchorInfo"] is! Map) {
          throw CoreError("斗鱼搜索主播响应格式错误", kind: CoreErrorKind.response);
        }
        final anchorInfo = item["anchorInfo"] as Map;
        final roomId = anchorInfo["rid"]?.toString().trim() ?? "";
        if (roomId.isEmpty || roomId == "null") {
          throw CoreError("斗鱼搜索主播缺少 rid", kind: CoreErrorKind.response);
        }
        var liveStatus =
            (int.tryParse(anchorInfo["isLive"].toString()) ?? 0) == 1;
        var roomType = (int.tryParse(anchorInfo["roomType"].toString()) ?? 0);
        var roomItem = LiveAnchorItem(
          roomId: roomId,
          avatar: anchorInfo["avatar"]?.toString() ?? "",
          userName: anchorInfo["nickName"]?.toString() ?? "",
          liveStatus: liveStatus && roomType == 0,
        );
        items.add(roomItem);
      }
      final hasMore = rawItems.length == 20;
      return LiveSearchAnchorResult(
        hasMore: hasMore,
        items: items,
        metadata: LiveSearchMetadata(
          continuation:
              hasMore ? SearchContinuation.more : SearchContinuation.done,
          origin: SearchOrigin.native,
        ),
      );
    } on CoreCancelledError {
      rethrow;
    } on CoreError {
      rethrow;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        CoreError(
          "斗鱼搜索主播响应解析失败",
          kind: CoreErrorKind.response,
          cause: error,
        ),
        stackTrace,
      );
    }
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    final roomInfo = await _getRoomInfo(roomId);
    final status = _parseRoomStatus(roomInfo);
    if (status.state == LiveStatusState.unknown) {
      throw CoreError("斗鱼直播状态未知", kind: CoreErrorKind.response);
    }
    return status.isLiveStream;
  }

  int parseHotNum(String hn) {
    try {
      var num = double.parse(hn.replaceAll("万", ""));
      if (hn.contains("万")) {
        num *= 10000;
      }
      return num.round();
    } catch (_) {
      return -999;
    }
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({
    required String roomId,
    LiveRoomDetail? detail,
  }) {
    //尚不支持
    return Future.value([]);
  }

  @override
  Future<List<LiveContributionRankItem>> getContributionRank({
    required String roomId,
    LiveRoomDetail? detail,
  }) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/interact/comm/fanshome/rank/top10",
      queryParameters: {"rid": roomId},
      header: {
        'referer': 'https://www.douyu.com/$roomId',
        'user-agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      },
    );
    final items = (result["data"]?["intimacyRank"] as List?) ?? const [];
    return items.map((item) {
      return LiveContributionRankItem(
        rank: int.tryParse(item["rank"].toString()) ?? 0,
        userName: item["nickname"]?.toString() ?? "",
        avatar: item["avatar"]?.toString() ?? "",
        scoreText: item["value"]?.toString() ?? "0",
        scoreDetail: "亲密度",
      );
    }).toList();
  }
}

class DouyuPlayData {
  final int rate;
  final List<String> cdns;
  final List<int> rateOrder;
  final Map<int, String> rateNames;

  DouyuPlayData(
    this.rate,
    this.cdns, {
    this.rateOrder = const [],
    this.rateNames = const {},
  });
}
