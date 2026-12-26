import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:simple_live_app/app/utils.dart';

import 'package:get/get.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:webview_flutter/webview_flutter.dart' as ohos;
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_core/simple_live_core.dart';

enum XiaohongshuSessionKind { room, discovery, host }

/// Owns the read-only WebView sessions used by Xiaohongshu.
///
/// Room signing, directory discovery, and主播身份签名各自拥有独立页面、就绪信号和
/// 响应通道。页面控制器由宿主 widget 持有，服务负责超时和取消。
class XiaohongshuWebSessionService extends GetxService
    implements
        XiaohongshuRequestBridge,
        XiaohongshuDiscoveryRequestBridge,
        XiaohongshuHostRequestBridge,
        XiaohongshuSessionLifecycle {
  XiaohongshuWebSessionService(
      {bool Function()? platformSupported,
      this.requestTimeout = const Duration(seconds: 30)})
      : _platformSupported = platformSupported ?? (() => isSupported);
  final bool Function() _platformSupported;
  final Duration requestTimeout;

  static const _profileUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/141.0.0.0 Safari/537.36';

  static String userAgentFor({required bool profile}) =>
      profile ? _profileUserAgent : XiaohongshuSite.defaultUserAgent;

  static XiaohongshuWebSessionService get instance => Get.find();
  static bool get isSupported =>
      Utils.isOhos || Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  final pageUrl = RxnString();
  final revision = 0.obs;
  Future<void> Function(String script)? evaluate;
  Completer<void>? _ready;
  final hostPageUrl = RxnString();
  final hostRevision = 0.obs;
  Future<void> Function(String script)? evaluateHost;
  Completer<void>? _hostReady;
  final discoveryPageUrl = RxnString();
  final discoveryRevision = 0.obs;
  Future<void> Function(String script)? evaluateDiscovery;
  Completer<void>? _discoveryReady;
  late final discoverySession = XiaohongshuDiscoverySession(
    openPage: _openDiscoveryPage,
    requestTimeout: requestTimeout,
  );
  final _pending = <String, Completer<dynamic>>{};
  final _pendingRooms = <String, String>{};
  final _pendingHost = <String, Completer<dynamic>>{};
  final _pendingHostRooms = <String, String>{};
  final _activeRooms = <String>{};
  Future<void> _queue = Future.value();
  Future<void> _hostQueue = Future.value();
  Future<void> _cookieChange = Future<void>.value();
  bool _closed = false;
  int _sequence = 0;
  final _roomEpoch = <String, int>{};
  int _roomSessionEpoch = 0;
  int _hostSessionEpoch = 0;
  int _transientRequests = 0;
  final _transientRoomRefs = <String, int>{};
  final _injectedCookieNames = <String>{};

  @override
  void onInit() {
    final site =
        Sites.allSites[Constant.kXiaohongshu]!.liveSite as XiaohongshuSite;
    site.requestBridge = this;
    site.discoveryRequestBridge = this;
    super.onInit();
  }

  static bool isAllowedNavigation(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443) {
      return false;
    }
    final host = uri.host.toLowerCase();
    final path = uri.path.isEmpty ? '/' : uri.path;
    if (host == 'edith.xiaohongshu.com') return path == '/';
    if (host == 'www.xiaohongshu.com' || host == 'xiaohongshu.com') {
      return path == '/' ||
          path == '/livelist' ||
          path.startsWith('/livestream/') ||
          RegExp(r'^/user/profile/[a-f0-9]{24}$').hasMatch(path);
    }
    return host == 'live-room.xiaohongshu.com' && path == '/';
  }

  static Set<String> cookieNames(String cookie) => {
        for (final part in cookie.split(';'))
          if (part.indexOf('=') > 0 &&
              RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(
                  part.substring(0, part.indexOf('=')).trim()))
            part.substring(0, part.indexOf('=')).trim()
      }..removeWhere((name) => name.isEmpty);

  void markCookiesInjected(String cookie) {
    _injectedCookieNames.addAll(cookieNames(cookie));
  }

  bool isCurrentSession(XiaohongshuSessionKind kind, int sessionRevision) {
    switch (kind) {
      case XiaohongshuSessionKind.room:
        return sessionRevision == revision.value;
      case XiaohongshuSessionKind.discovery:
        return sessionRevision == discoveryRevision.value;
      case XiaohongshuSessionKind.host:
        return sessionRevision == hostRevision.value;
    }
  }

  void attachEvaluator(XiaohongshuSessionKind kind,
      Future<void> Function(String script) run, int sessionRevision) {
    if (_closed || !isCurrentSession(kind, sessionRevision)) return;
    switch (kind) {
      case XiaohongshuSessionKind.room:
        evaluate = run;
        break;
      case XiaohongshuSessionKind.discovery:
        evaluateDiscovery = run;
        break;
      case XiaohongshuSessionKind.host:
        evaluateHost = run;
        break;
    }
  }

  void loaded({String? url, int? sessionRevision}) {
    if ((url != null && url != pageUrl.value) ||
        (sessionRevision != null && sessionRevision != revision.value)) {
      return;
    }
    if (_ready?.isCompleted == false) _ready!.complete();
  }

  void loadedDiscovery({String? url, int? sessionRevision}) {
    if ((url != null && url != discoveryPageUrl.value) ||
        (sessionRevision != null &&
            sessionRevision != discoveryRevision.value)) {
      return;
    }
    if (_discoveryReady?.isCompleted == false) _discoveryReady!.complete();
  }

  void loadedHost({String? url, int? sessionRevision}) {
    if ((url != null && url != hostPageUrl.value) ||
        (sessionRevision != null && sessionRevision != hostRevision.value)) {
      return;
    }
    if (_hostReady?.isCompleted == false) _hostReady!.complete();
  }

  void receiveDiscovery(dynamic payload) => discoverySession.receive(payload);

  void discoveryHostDetached(int sessionRevision) {
    if (_closed ||
        sessionRevision != discoveryRevision.value ||
        discoveryPageUrl.value == null) {
      return;
    }
    discoverySession.reset().ignore();
  }

  void roomHostDetached(int sessionRevision) {
    if (_closed || sessionRevision != revision.value) return;
    _roomSessionEpoch++;
    _cancelRoomRequests();
    evaluate = null;
    pageUrl.value = null;
    revision.value++;
    final ready = _ready;
    _ready = null;
    if (ready?.isCompleted == false) ready!.complete();
  }

  void hostHostDetached(int sessionRevision) {
    if (_closed || sessionRevision != hostRevision.value) return;
    _hostSessionEpoch++;
    _cancelHostRequests();
    evaluateHost = null;
    hostPageUrl.value = null;
    hostRevision.value++;
    final ready = _hostReady;
    _hostReady = null;
    if (ready?.isCompleted == false) ready!.complete();
  }

  @override
  Future<dynamic> requestDiscovery({
    required String path,
    Map<String, dynamic> query = const <String, dynamic>{},
  }) =>
      discoverySession.requestDiscovery(path: path, query: query);

  Future<XiaohongshuDiscoveryPage> _openDiscoveryPage(
      void Function(dynamic) receive) async {
    await _cookieChange;
    if (_closed || !_platformSupported()) {
      throw CoreError('此设备未提供小红书网页签名能力');
    }
    final ready = Completer<void>();
    if (_discoveryReady?.isCompleted == false) _discoveryReady!.complete();
    _discoveryReady = ready;
    final currentRevision = ++discoveryRevision.value;
    evaluateDiscovery = null;
    discoveryPageUrl.value = XiaohongshuDiscoverySession.pageUrl;
    return XiaohongshuDiscoveryPage(
      evaluate: (script) async {
        await ready.future.timeout(requestTimeout);
        if (_closed || currentRevision != discoveryRevision.value) {
          throw CoreCancelledError();
        }
        final run = evaluateDiscovery;
        if (run == null) throw CoreError('此设备无法建立小红书列表网页会话');
        await run(script);
      },
      close: () async {
        if (currentRevision != discoveryRevision.value) return;
        discoveryRevision.value++;
        evaluateDiscovery = null;
        discoveryPageUrl.value = null;
        _discoveryReady = null;
        if (!ready.isCompleted) ready.complete();
      },
    );
  }

  @override
  Future<dynamic> requestHost({
    required String hostId,
    required String roomId,
  }) {
    final normalizedHost = hostId.trim().toLowerCase();
    final normalizedRoom = XiaohongshuSite.normalizeRoomId(roomId);
    if (!RegExp(r'^[a-f0-9]{24}$').hasMatch(normalizedHost) ||
        normalizedRoom == null) {
      return Future<dynamic>.error(CoreError('小红书主播请求参数无效'));
    }
    final epoch = _roomEpoch[normalizedRoom] ?? 0;
    final sessionEpoch = _hostSessionEpoch;
    final task = _hostQueue.then((_) async {
      await _cookieChange;
      if (_hostSessionEpoch != sessionEpoch) throw CoreCancelledError();
      _checkRoom(normalizedRoom, epoch);
      return _requestHost(normalizedHost, normalizedRoom, epoch, sessionEpoch);
    });
    _hostQueue = task.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return task;
  }

  Future<dynamic> _requestHost(
      String hostId, String roomId, int epoch, int sessionEpoch) async {
    if (_closed || !_platformSupported()) throw CoreCancelledError();
    final page = '${XiaohongshuSite.webBaseUrl}/user/profile/$hostId';
    for (var attempt = 0; attempt < 2; attempt++) {
      if (hostPageUrl.value != page || _hostReady == null) {
        final oldReady = _hostReady;
        if (oldReady?.isCompleted == false) oldReady!.complete();
        evaluateHost = null;
        _hostReady = Completer<void>();
        hostPageUrl.value = page;
      }
      final id = 'host:${++_sequence}';
      final response = Completer<dynamic>();
      _pendingHost[id] = response;
      _pendingHostRooms[id] = roomId;
      try {
        await Future.any<void>([
          _hostReady!.future,
          response.future.then<void>((_) {}),
        ]).timeout(requestTimeout);
        if (_hostSessionEpoch != sessionEpoch) throw CoreCancelledError();
        _checkRoom(roomId, epoch);
        final run = evaluateHost;
        if (run == null) throw CoreError('此设备无法建立小红书主播会话');
        await run(buildHostRequestScript(
          id: id,
          hostId: hostId,
          roomId: roomId,
        ));
        final result = await response.future.timeout(requestTimeout);
        if (_hostSessionEpoch != sessionEpoch) throw CoreCancelledError();
        _checkRoom(roomId, epoch);
        return result;
      } on CoreError catch (error) {
        if (attempt == 0 && error.statusCode == 406) {
          continue;
        }
        rethrow;
      } on TimeoutException {
        throw CoreError('小红书主播会话超时', kind: CoreErrorKind.network);
      } finally {
        _pendingHost.remove(id);
        _pendingHostRooms.remove(id);
        _resetHostPage(clearUrl: true);
      }
    }
    throw CoreError('小红书主播会话不可用');
  }

  void receive(dynamic payload) {
    try {
      final data = payload is String ? jsonDecode(payload) : payload;
      if (data is! Map) return;
      final id = data['id']?.toString();
      final pending = _pending.remove(id);
      _pendingRooms.remove(id);
      if (pending == null || pending.isCompleted) return;
      final status = int.tryParse('${data['status']}') ?? 0;
      if (data['ok'] != true) {
        pending.completeError(CoreError(
          status == 406 ? '小红书网页签名已失效' : '小红书网页请求不可用',
          statusCode: status,
          retryAfter: data['retryAfter']?.toString(),
          kind: status == 0 ? CoreErrorKind.network : CoreErrorKind.http,
        ));
      } else {
        pending.complete(data['data']);
      }
    } catch (_) {
      // Malformed page messages cannot complete another request.
    }
  }

  void receiveHost(dynamic payload) {
    try {
      final data = payload is String ? jsonDecode(payload) : payload;
      if (data is! Map) return;
      final pending = _pendingHost.remove(data['id']?.toString());
      _pendingHostRooms.remove(data['id']?.toString());
      if (pending == null || pending.isCompleted) return;
      final status = int.tryParse('${data['status']}') ?? 0;
      if (data['ok'] == true) {
        pending.complete(data['data']);
      } else {
        pending.completeError(CoreError(
          status == 406 ? '小红书主播网页签名已失效' : '小红书主播请求不可用',
          statusCode: status,
          kind: status == 0 ? CoreErrorKind.network : CoreErrorKind.http,
        ));
      }
    } catch (_) {}
  }

  @override
  Future<void> releaseRoom(String roomId) async {
    _roomEpoch[roomId] = (_roomEpoch[roomId] ?? 0) + 1;
    _activeRooms.remove(roomId);
    final ids =
        _pendingRooms.keys.where((id) => _pendingRooms[id] == roomId).toList();
    for (final id in ids) {
      _pendingRooms.remove(id);
      final pending = _pending.remove(id);
      if (pending != null && !pending.isCompleted) {
        pending.completeError(CoreCancelledError());
      }
    }
    final hostIds = _pendingHostRooms.entries
        .where((entry) => entry.value == roomId)
        .map((entry) => entry.key)
        .toList();
    for (final id in hostIds) {
      _pendingHostRooms.remove(id);
      final pending = _pendingHost.remove(id);
      if (pending != null && !pending.isCompleted) {
        pending.completeError(CoreCancelledError());
      }
    }
    await _closeRoomSessionIfUnused();
  }

  void _cancelRoomRequests() {
    for (final pending in _pending.values) {
      if (!pending.isCompleted) pending.completeError(CoreCancelledError());
    }
    _pending.clear();
    _pendingRooms.clear();
    _activeRooms.clear();
    _transientRoomRefs.clear();
    _transientRequests = 0;
  }

  void _cancelHostRequests() {
    for (final pending in _pendingHost.values) {
      if (!pending.isCompleted) pending.completeError(CoreCancelledError());
    }
    _pendingHost.clear();
    _pendingHostRooms.clear();
  }

  Future<void> cookieChanged(String previousCookie) {
    // Retire old callbacks synchronously, before the browser jar is updated.
    _roomSessionEpoch++;
    _hostSessionEpoch++;
    _cancelRoomRequests();
    _resetRoomPage(clearUrl: true);
    _cancelHostRequests();
    _resetHostPage(clearUrl: true);
    final closingDirectory = discoverySession.reset();
    (Sites.allSites[Constant.kXiaohongshu]!.liveSite as XiaohongshuSite)
        .resetDiscoveryPagination();
    final update = _cookieChange.then((_) async {
      await closingDirectory;
      await _changeCookie(previousCookie);
    });
    _cookieChange = update;
    return update;
  }

  Future<void> _changeCookie(String previousCookie) async {
    if (!_platformSupported()) return;
    try {
      // Only overwrite cookies previously injected by this account; never clear
      // the shared browser jar used by the other platforms.
      final names = cookieNames(previousCookie)
          .where(_injectedCookieNames.contains)
          .toList();
      for (final name in names) {
        if (Utils.isOhos) {
          await ohos.WebViewCookieManager().setCookie(ohos.WebViewCookie(
              name: name, value: '', domain: '.xiaohongshu.com', path: '/'));
        } else {
          await CookieManager.instance().deleteCookie(
              url: WebUri(XiaohongshuSite.webBaseUrl),
              name: name,
              domain: '.xiaohongshu.com',
              path: '/');
        }
      }
    } catch (_) {}
    _injectedCookieNames.clear();
  }

  Future<void> reset() async {
    _resetRoomPage();
  }

  void _checkRoom(String roomId, int epoch) {
    if (_closed || (_roomEpoch[roomId] ?? 0) != epoch) {
      throw CoreCancelledError();
    }
  }

  void _resetRoomPage({bool clearUrl = false}) {
    final oldReady = _ready;
    evaluate = null;
    _ready = Completer<void>();
    revision.value++;
    if (oldReady?.isCompleted == false) oldReady!.complete();
    if (clearUrl) {
      pageUrl.value = null;
      _ready = null;
    }
  }

  void _resetHostPage({bool clearUrl = false}) {
    final oldReady = _hostReady;
    evaluateHost = null;
    _hostReady = Completer<void>();
    hostRevision.value++;
    if (oldReady?.isCompleted == false) oldReady!.complete();
    if (clearUrl) {
      hostPageUrl.value = null;
      _hostReady = null;
    }
  }

  @override
  Future<dynamic> request(
      {required String method,
      required String path,
      Map<String, dynamic>? query,
      dynamic body}) {
    final parameters = query ?? const <String, dynamic>{};
    final roomId = XiaohongshuSite.normalizeRoomId(
        '${parameters['roomId'] ?? ''}');
    final eligible = roomId != null &&
        method == 'GET' &&
        body == null &&
        isAllowedRoomRequest(path, parameters);
    final isInteraction =
        eligible && path == XiaohongshuSite.interactionPath;
    if (eligible) {
      if (isInteraction) {
        _activeRooms.add(roomId);
      } else {
        _transientRequests++;
        _transientRoomRefs.update(roomId, (count) => count + 1,
            ifAbsent: () => 1);
      }
    }
    final epoch = roomId == null ? 0 : (_roomEpoch[roomId] ?? 0);
    final sessionEpoch = _roomSessionEpoch;
    final task = _queue.then((_) async {
      await _cookieChange;
      if (_closed ||
          (roomId != null && (_roomEpoch[roomId] ?? 0) != epoch) ||
          _roomSessionEpoch != sessionEpoch) {
        throw CoreCancelledError();
      }
      return _request(method, path, query, body, epoch);
    });
    _queue = task.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    if (!eligible || isInteraction) return task;
    return task.whenComplete(() {
      if (sessionEpoch == _roomSessionEpoch) {
        _releaseTransientReference(roomId);
      }
    });
  }

  void _releaseTransientReference(String roomId) {
    if (_transientRequests > 0) _transientRequests--;
    final count = _transientRoomRefs[roomId] ?? 0;
    if (count <= 1) {
      _transientRoomRefs.remove(roomId);
    } else {
      _transientRoomRefs[roomId] = count - 1;
    }
    _closeRoomSessionIfUnused().ignore();
  }

  Future<void> _closeRoomSessionIfUnused() async {
    if (_activeRooms.isNotEmpty || _transientRequests > 0) return;
    pageUrl.value = null;
    evaluate = null;
    if (_ready?.isCompleted == false) _ready!.complete();
    _ready = null;
  }

  Future<dynamic> _request(String method, String path,
      Map<String, dynamic>? query, dynamic body, int epoch) async {
    if (_closed) throw CoreCancelledError();
    if (!_platformSupported()) throw CoreError('此设备未提供小红书网页签名能力');
    final parameters = query ?? const <String, dynamic>{};
    if (method != 'GET' || body != null || !isAllowedRoomRequest(path, parameters)) {
      throw CoreError('小红书会话仅允许已确认的只读请求', kind: CoreErrorKind.response);
    }
    final roomId = XiaohongshuSite.normalizeRoomId('${parameters['roomId'] ?? ''}');
    if (roomId == null) throw CoreError('小红书房间号无效');
    final url = '${XiaohongshuSite.webBaseUrl}/livestream/$roomId';
    // Signing covers the request URL; one same-origin page can serve every
    // open room without reloading the browser for each polling tick.
    if (pageUrl.value == null || _ready == null) {
      evaluate = null;
      _ready = Completer<void>();
      pageUrl.value = url;
    }
    final sessionEpoch = _roomSessionEpoch;
    void checkCurrent() {
      _checkRoom(roomId, epoch);
      if (sessionEpoch != _roomSessionEpoch) throw CoreCancelledError();
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      final id = '${++_sequence}';
      final completer = Completer<dynamic>();
      try {
        final ready = _ready!;
        await ready.future.timeout(requestTimeout);
        checkCurrent();
        final run = evaluate;
        if (run == null) throw CoreError('此设备无法建立小红书网页会话');
        completer.future.ignore();
        _pending[id] = completer;
        _pendingRooms[id] = roomId;
        await run(buildRequestScript(id: id, path: path, query: parameters));
        final data = await completer.future.timeout(requestTimeout);
        checkCurrent();
        return data;
      } on CoreError catch (error) {
        checkCurrent();
        if (attempt == 0 && error.statusCode == 406) {
          await reset();
          if (path == XiaohongshuSite.interactionPath) rethrow;
          continue;
        }
        rethrow;
      } on TimeoutException {
        checkCurrent();
        throw CoreError('小红书网页会话超时', kind: CoreErrorKind.network);
      } finally {
        _pending.remove(id);
        _pendingRooms.remove(id);
      }
    }
    throw CoreError('小红书网页会话不可用');
  }

  static String buildRequestScript(
      {required String id,
      required String path,
      required Map<String, dynamic> query}) {
    if (!isAllowedRoomRequest(path, query)) {
      throw ArgumentError('room request');
    }
    final payload = jsonEncode({'id': id, 'path': path, 'query': query});
    return '''(async function() {
      const args = $payload;
      function send(value) {
        const message = JSON.stringify(value);
        if (window.XiaohongshuBridge) window.XiaohongshuBridge.postMessage(message);
        else if (window.flutter_inappwebview) window.flutter_inappwebview.callHandler('XiaohongshuBridge', message);
      }
      try {
        for (let i = 0; i < 100 && typeof window.sign !== 'function'; i++) {
          await new Promise(resolve => setTimeout(resolve, 100));
        }
        if (typeof window.sign !== 'function') {
          send({id: args.id, ok: false, status: 406}); return;
        }
        const query = new URLSearchParams(args.query).toString();
        const path = args.path + (query ? '?' + query : '');
        const headers = Object.assign({}, window.sign(path, undefined) || {},
          typeof window.f === 'function' ? window.f() : {});
        const response = await fetch('https://live-room.xiaohongshu.com' + path,
          {method: 'GET', headers, credentials: 'include'});
        if (response.status === 429) {
          send({id: args.id, ok: false, status: 429,
            retryAfter: response.headers.get('Retry-After')});
          return;
        }
        const data = await response.json();
        send({id: args.id, ok: response.ok, status: response.status, data});
      } catch (_) { send({id: args.id, ok: false, status: 0}); }
    })();''';
  }

  static bool isAllowedRoomRequest(String path, Map<String, dynamic> query) {
    const base = {'roomId'};
    const interaction = {
      'roomId',
      'startTimestamp',
      'size',
      'needPraise',
      'needViewer',
    };
    final keys = path == XiaohongshuSite.interactionPath
        ? interaction
        : path == XiaohongshuSite.roomInfoPath ||
                path == XiaohongshuSite.statusPath ||
                path == XiaohongshuSite.aggregatePath ||
                path == XiaohongshuSite.stopInfoPath
            ? base
            : null;
    if (keys == null || query.keys.any((key) => !keys.contains(key))) return false;
    final roomId = query['roomId'];
    if (roomId is! String || XiaohongshuSite.normalizeRoomId(roomId) == null) {
      return false;
    }
    if (path == XiaohongshuSite.interactionPath) {
      final start = query['startTimestamp'];
      final size = query['size'];
      if ((start != null && (start is! num || start < 0)) ||
          (size != null && (size is! num || size < 1 || size > 100))) {
        return false;
      }
      for (final key in const ['needPraise', 'needViewer']) {
        if (query.containsKey(key) && query[key] is! bool) return false;
      }
    }
    return true;
  }

  static String buildHostRequestScript({
    required String id,
    required String hostId,
    String? roomId,
  }) {
    final payload = jsonEncode({'id': id, 'hostId': hostId});
    return '''(async function() {
      const args = $payload;
      function send(value) {
        const message = JSON.stringify(value);
        if (window.XiaohongshuBridge) window.XiaohongshuBridge.postMessage(message);
        else if (window.flutter_inappwebview) window.flutter_inappwebview.callHandler('XiaohongshuBridge', message);
      }
      try {
        for (let i = 0; i < 100 && typeof window._webmsxyw !== 'function' &&
             typeof window.sign !== 'function'; i++) {
          await new Promise(resolve => setTimeout(resolve, 100));
        }
        if (typeof window._webmsxyw !== 'function' &&
            typeof window.sign !== 'function') {
          send({id: args.id, ok: false, status: 406}); return;
        }
        const path = '/api/sns/web/v1/user/hover_card?' + new URLSearchParams([
          ['target_user_id', args.hostId],
          ['image_formats', 'jpg,webp'],
          ['xsec_source', 'pc_hovercard'],
          ['xsec_token', '']
        ]).toString();
        const headers = typeof window._webmsxyw === 'function'
          ? window._webmsxyw(path, undefined)
          : window.sign(path, undefined);
        if (!headers || typeof headers !== 'object') {
          send({id: args.id, ok: false, status: 406}); return;
        }
        const response = await fetch('https://edith.xiaohongshu.com' + path, {
          method: 'GET', headers: headers, credentials: 'include', redirect: 'error'
        });
        const data = await response.json();
        send({id: args.id, ok: response.ok, status: response.status, data: data});
      } catch (_) { send({id: args.id, ok: false, status: 0}); }
    })();''';
  }

  @override
  void onClose() {
    _closed = true;
    final site =
        Sites.allSites[Constant.kXiaohongshu]!.liveSite as XiaohongshuSite;
    if (identical(site.requestBridge, this)) site.requestBridge = null;
    if (identical(site.discoveryRequestBridge, this)) {
      site.discoveryRequestBridge = null;
    }
    _cancelRoomRequests();
    _cancelHostRequests();
    pageUrl.value = null;
    discoveryPageUrl.value = null;
    evaluate = null;
    evaluateDiscovery = null;
    if (_ready?.isCompleted == false) _ready!.complete();
    evaluateHost = null;
    hostPageUrl.value = null;
    if (_hostReady?.isCompleted == false) _hostReady!.complete();
    if (_discoveryReady?.isCompleted == false) _discoveryReady!.complete();
    discoverySession.close().ignore();
    super.onClose();
  }
}
