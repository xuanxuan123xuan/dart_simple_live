import 'dart:async';
import 'dart:io' show HttpDate;

import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/danmaku/xiaohongshu_emoji_assets.dart';
import 'package:simple_live_core/src/interface/live_danmaku.dart';
import 'package:simple_live_core/src/model/live_message.dart';

typedef XiaohongshuInteractionFetcher = Future<XiaohongshuInteractionPage>
    Function(int startTimestamp);
typedef XiaohongshuDanmakuStopCallback = Future<void> Function();

/// The direct transport was refused. Switching to the site's existing WebView
/// consumes a request from the same polling round, without a backoff delay.
class XiaohongshuInteractionNeedsWebSession extends CoreError {
  XiaohongshuInteractionNeedsWebSession(int status)
      : super('小红书评论需要网页会话', statusCode: status, kind: CoreErrorKind.http);
}

class XiaohongshuComment {
  XiaohongshuComment({
    this.id = '',
    required this.userName,
    required this.message,
    this.timestamp = '',
    this.avatar = '',
  });

  final String id;
  final String userName;
  final String message;
  final String timestamp;
  final String avatar;
}

class XiaohongshuInteractionPage {
  XiaohongshuInteractionPage({
    required this.comments,
    this.endTimestamp = 0,
    this.nextRequestInterval = const Duration(seconds: 5),
    required this.viewerCount,
    required this.praiseCount,
    this.hasViewerCount = true,
  });

  final List<XiaohongshuComment> comments;
  final int endTimestamp;
  final Duration nextRequestInterval;
  final int viewerCount;
  final int praiseCount;
  final bool hasViewerCount;

  factory XiaohongshuInteractionPage.fromResponse(dynamic response) {
    Never invalid([int status = 0]) => throw CoreError(
          '小红书评论响应异常',
          kind: CoreErrorKind.response,
          statusCode: status,
        );
    if (response is! Map) invalid();
    final code = response['code']?.toString();
    if (response['success'] == false || (code != null && code != '0')) {
      invalid(switch (code) {
        '-101' || '401' => 401,
        '403' => 403,
        '429' => 429,
        _ => 0,
      });
    }
    final data = response.containsKey('data') ? response['data'] : response;
    if (data is! Map) invalid();
    final comments = <XiaohongshuComment>[];
    final rawComments = data['comments'];
    final viewerValue = data['displayViewerCount'] ?? data['viewerCount'];
    if (data.containsKey('comments') && rawComments is! List) invalid();
    if (rawComments == null &&
        viewerValue == null &&
        data['endTimestamp'] == null) {
      invalid();
    }
    if (data.containsKey('endTimestamp') &&
        (int.tryParse('${data['endTimestamp']}') ?? -1) < 0) {
      invalid();
    }
    if (rawComments is List) {
      for (final raw in rawComments) {
        if (raw is! Map) continue;
        final profile = raw['profile'] is Map
            ? raw['profile'] as Map
            : const <dynamic, dynamic>{};
        if (raw['desc'] is! String) continue;
        final message = (raw['desc'] as String).trim();
        final userName = profile['nickname']?.toString().trim() ?? '';
        if (message.isEmpty) continue;
        comments.add(XiaohongshuComment(
          id: _firstText([raw['id'], raw['commentId']]),
          userName: userName.isEmpty ? '小红书用户' : userName,
          message: message,
          timestamp: _firstText([
            raw['timestamp'],
            raw['createTime'],
            raw['createdAt'],
            raw['create_time'],
            raw['time'],
          ]),
          avatar: _firstText([profile['avatar'], profile['images']]),
        ));
      }
      if (rawComments.isNotEmpty && comments.isEmpty) invalid();
    }
    final interval = _int(
      data['nextRequestInterval'] ?? data['next_request_interval'],
    );
    final praiseValue = data['displayPraiseCount'] ?? data['praiseCount'];
    return XiaohongshuInteractionPage(
      comments: comments,
      endTimestamp: _int(data['endTimestamp']),
      nextRequestInterval: Duration(
        milliseconds: interval > 0 ? interval : 5000,
      ),
      viewerCount: _count(viewerValue),
      praiseCount: _count(praiseValue),
      hasViewerCount: viewerValue != null,
    );
  }

  static String _firstText(Iterable<dynamic> values) {
    for (final value in values) {
      final text = value?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  static int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static int _count(dynamic value) {
    if (value is num) return value.toInt();
    final text = value?.toString().trim().replaceAll(',', '') ?? '';
    final direct = int.tryParse(text);
    if (direct != null) return direct;
    final match = RegExp(r'^(\d+(?:\.\d+)?)(万|千|w)?\+?$', caseSensitive: false)
        .firstMatch(text);
    if (match == null) return 0;
    final count = double.tryParse(match.group(1)!);
    if (count == null) return 0;
    final unit = match.group(2)?.toLowerCase();
    final multiplier = switch (unit) {
      '千' => 1000,
      '万' || 'w' => 10000,
      _ => 1,
    };
    return (count * multiplier).round();
  }
}

class XiaohongshuDanmakuArgs {
  XiaohongshuDanmakuArgs({
    required this.roomId,
    required this.fetchPage,
    this.onStop,
    this.retryDelay = const Duration(seconds: 1),
    this.pollingIntervalOverride,
  });

  final String roomId;
  final XiaohongshuInteractionFetcher fetchPage;
  final XiaohongshuDanmakuStopCallback? onStop;

  /// Delay between the limited retries of a failed interaction request.
  final Duration retryDelay;

  /// Optional scheduling override for deterministic clients and tests.
  final Duration? pollingIntervalOverride;
}

class XiaohongshuDanmaku implements LiveDanmaku {
  XiaohongshuDanmaku() : _limits = {};
  XiaohongshuDanmaku._(this._limits);

  final Map<String, _RateLimit> _limits;
  static const int _maxAttempts = 3;

  Timer? _timer;
  Completer<void>? _retryWaiter;
  bool _stopped = true;
  int _cursor = 0;
  int _generation = 0;
  XiaohongshuDanmakuArgs? _activeArgs;
  final Set<String> _seen = <String>{};

  @override
  Function(LiveMessage msg)? onMessage;

  @override
  Function(String msg)? onClose;

  @override
  Function()? onReady;

  @override
  int heartbeatTime = 5000;

  @override
  void heartbeat() {}

  @override
  Future<void> start(dynamic args) async {
    final nextArgs = args is XiaohongshuDanmakuArgs ? args : null;
    final invalidation = _invalidateCurrentRun(nextArgs);
    final generation = _generation;
    await invalidation;
    if (nextArgs == null) return;
    if (generation != _generation) return;
    _stopped = false;
    final page = await _fetchPageWithRetries(nextArgs, 0, generation);
    if (page == null || !_isCurrent(generation)) return;

    _consume(page, generation);
    if (!_isCurrent(generation)) return;
    if (page.endTimestamp > _cursor) _cursor = page.endTimestamp;
    onReady?.call();
    _schedule(nextArgs, page.nextRequestInterval, generation);
  }

  void _schedule(
    XiaohongshuDanmakuArgs args,
    Duration delay,
    int generation,
  ) {
    if (!_isCurrent(generation)) return;
    _timer?.cancel();
    _timer = Timer(
      args.pollingIntervalOverride ?? delay,
      () => _poll(args, generation),
    );
  }

  Future<void> _poll(XiaohongshuDanmakuArgs args, int generation) async {
    if (!_isCurrent(generation)) return;
    _timer = null;
    final cursor = _cursor;
    final page = await _fetchPageWithRetries(args, cursor, generation);
    if (page == null || !_isCurrent(generation)) return;

    _consume(page, generation);
    if (!_isCurrent(generation)) return;
    if (page.endTimestamp > _cursor) _cursor = page.endTimestamp;
    _schedule(args, page.nextRequestInterval, generation);
  }

  Future<XiaohongshuInteractionPage?> _fetchPageWithRetries(
    XiaohongshuDanmakuArgs args,
    int cursor,
    int generation,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      if (!_isCurrent(generation)) return null;
      if ((_limits[args.roomId]?.remainingSeconds ?? 0) > 0) {
        _finishWithError(CoreError('限流', statusCode: 429), generation);
        return null;
      }
      try {
        final page = await args.fetchPage(cursor);
        return _isCurrent(generation) ? page : null;
      } catch (error) {
        if (!_isCurrent(generation)) return null;
        if (error is XiaohongshuInteractionNeedsWebSession) {
          lastError = error;
          continue;
        }
        if (error is CoreError && error.statusCode == 429) {
          _limits.removeWhere((_, limit) => limit.remainingSeconds == 0);
          _limits[args.roomId] = _RateLimit()..pause(error.retryAfter);
        }
        if (error is CoreError &&
            (error.kind == CoreErrorKind.cancelled ||
                error.kind == CoreErrorKind.response ||
                (error.statusCode >= 400 &&
                    error.statusCode < 500 &&
                    error.statusCode != 408))) {
          _finishWithError(error, generation);
          return null;
        }
        lastError = error;
        if (attempt + 1 < _maxAttempts && args.retryDelay > Duration.zero) {
          await _waitBeforeRetry(args.retryDelay, generation);
        }
      }
    }
    if (_isCurrent(generation)) _finishWithError(lastError!, generation);
    return null;
  }

  void _finishWithError(Object error, int generation) {
    if (!_isCurrent(generation)) return;
    _stopped = true;
    _cancelTimer();
    _generation++;
    final message = _messageForError(error);
    final onStop = _activeArgs?.onStop;
    _activeArgs = null;
    unawaited(_notifyStopped(onStop));
    onClose?.call(message);
  }

  void _consume(XiaohongshuInteractionPage page, int generation) {
    if (page.hasViewerCount) {
      onMessage?.call(LiveMessage(
        type: LiveMessageType.online,
        userName: '',
        message: '',
        data: page.viewerCount,
        color: LiveMessageColor.white,
      ));
    }
    for (final comment in page.comments) {
      if (!_isCurrent(generation)) return;
      final fingerprint = _fingerprint(comment);
      if (!_seen.add(fingerprint)) continue;
      if (_seen.length > 1000) _seen.remove(_seen.first);
      final spans = _emojiSpans(comment.message);
      onMessage?.call(LiveMessage(
        type: LiveMessageType.chat,
        userName: comment.userName,
        message: comment.message,
        color: LiveMessageColor.white,
        spans: spans,
        imageUrls: spans
            ?.map((span) => span.imageUrl)
            .whereType<String>()
            .toSet()
            .toList(),
      ));
    }
  }

  static final _emojiToken = RegExp(r'\[[^\[\]\r\n]{1,16}\]');

  static List<LiveMessageSpan>? _emojiSpans(String message) {
    if (!message.contains('[')) return null;
    final spans = <LiveMessageSpan>[];
    var start = 0;
    for (final match in _emojiToken.allMatches(message)) {
      final token = match.group(0)!;
      final url = xiaohongshuEmojiAssets[token];
      if (url == null) continue;
      if (start < match.start) {
        spans.add(LiveMessageSpan.text(message.substring(start, match.start)));
      }
      spans.add(LiveMessageSpan.image(url, fallbackText: token));
      start = match.end;
    }
    if (spans.isEmpty) return null;
    if (start < message.length) {
      spans.add(LiveMessageSpan.text(message.substring(start)));
    }
    return spans;
  }

  String _fingerprint(XiaohongshuComment comment) {
    if (comment.id.isNotEmpty) return 'id:${comment.id}';
    // Page cursors change even when the same comment is repeated. Without
    // timestamps identical messages from one author can therefore coalesce.
    return 'text:${comment.timestamp}|${comment.userName.length}:${comment.userName}|${comment.message}';
  }

  String _messageForError(Object error) {
    if (error is XiaohongshuWebSessionUnavailableError) return error.message;
    if (error is! CoreError) return '小红书评论连接失败，请稍后重试';

    switch (error.statusCode) {
      case 406:
        return '小红书评论请求需要重新建立网页会话';
      case 401:
        return '小红书评论需要登录，请重新登录后重连弹幕';
      case 403:
        return '小红书评论访问受限，请检查网页会话';
      case 404:
        return '小红书直播间评论不可用';
      case 429:
        final seconds = _limits[_activeArgs?.roomId]?.remainingSeconds ?? 0;
        return '小红书评论请求过于频繁，请在$seconds秒后重连';
    }

    return switch (error.kind) {
      CoreErrorKind.cancelled => '小红书评论请求已取消',
      CoreErrorKind.network => '小红书评论网络连接失败，请检查网络后重试',
      CoreErrorKind.http => '小红书评论请求失败，请稍后重试',
      CoreErrorKind.response => '小红书评论响应异常，请稍后重试',
      CoreErrorKind.search || CoreErrorKind.unknown => '小红书评论连接失败，请稍后重试',
    };
  }

  bool _isCurrent(int generation) => !_stopped && generation == _generation;

  Future<int> _invalidateCurrentRun(
    XiaohongshuDanmakuArgs? nextArgs,
  ) async {
    _generation++;
    final generation = _generation;
    _stopped = true;
    _cancelTimer();
    _cursor = 0;
    _seen.clear();
    final onStop = _activeArgs?.onStop;
    _activeArgs = nextArgs;
    await _notifyStopped(onStop);
    return generation;
  }

  Future<void> _waitBeforeRetry(Duration delay, int generation) {
    if (!_isCurrent(generation)) return Future<void>.value();
    final waiter = Completer<void>();
    _retryWaiter = waiter;
    _timer = Timer(delay, () {
      if (identical(_retryWaiter, waiter)) {
        _retryWaiter = null;
        _timer = null;
      }
      if (!waiter.isCompleted) waiter.complete();
    });
    return waiter.future;
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
    final waiter = _retryWaiter;
    _retryWaiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  Future<void> _notifyStopped(XiaohongshuDanmakuStopCallback? onStop) async {
    if (onStop == null) return;
    try {
      await onStop();
    } catch (_) {
      // Stopping the polling loop must remain safe if the web session is gone.
    }
  }

  @override
  Future<void> stop() async {
    await _invalidateCurrentRun(null);
  }
}

class _RateLimit {
  DateTime? _until;

  int get remainingSeconds {
    final ms = _until?.difference(DateTime.now()).inMilliseconds ?? 0;
    return ms <= 0 ? 0 : (ms + 999) ~/ 1000;
  }

  void pause(String? header) {
    final value = header?.trim() ?? '';
    final seconds = int.tryParse(value);
    if (seconds != null && seconds > 0 && seconds <= 8640000000) {
      _until = DateTime.now().add(Duration(seconds: seconds));
    } else {
      try {
        _until = HttpDate.parse(value);
      } catch (_) {
        _until = null;
      }
    }
    if (remainingSeconds == 0) {
      _until = DateTime.now().add(const Duration(seconds: 5));
    }
  }
}

/// One polling loop per room, even if a full-screen view and a tile coexist.
class XiaohongshuDanmakuPool {
  final _rooms = <String, _RoomFeed>{};
  final _limits = <String, _RateLimit>{};

  LiveDanmaku subscribe() => _Subscription(this);

  void accountChanged() {
    for (final feed in _rooms.values.toList()) {
      feed.close('小红书账号已切换，请重连弹幕');
    }
  }
}

class _RoomFeed {
  _RoomFeed(this.pool, this.id)
      : receiver = XiaohongshuDanmaku._(pool._limits) {
    receiver.onMessage = (message) {
      for (final listener in listeners.toList()) {
        if (listener.feed == this) listener.onMessage?.call(message);
      }
    };
    receiver.onReady = () {
      ready = true;
      for (final listener in listeners.toList()) {
        if (listener.feed == this) listener.onReady?.call();
      }
    };
    receiver.onClose = close;
  }

  final XiaohongshuDanmakuPool pool;
  final String id;
  final XiaohongshuDanmaku receiver;
  final listeners = <_Subscription>{};
  bool ready = false;

  void close(String reason) {
    pool._rooms.remove(id);
    unawaited(receiver.stop());
    for (final listener in listeners.toList()) {
      if (listener.feed != this) continue;
      listener.feed = null;
      listener.onClose?.call(reason);
    }
    listeners.clear();
  }
}

class _Subscription extends LiveDanmaku {
  _Subscription(this.pool);
  final XiaohongshuDanmakuPool pool;
  _RoomFeed? feed;

  @override
  Future<void> start(dynamic args) async {
    if (args is! XiaohongshuDanmakuArgs) return stop();
    if (feed?.id == args.roomId) return;
    unawaited(stop());
    final room = pool._rooms
        .putIfAbsent(args.roomId, () => _RoomFeed(pool, args.roomId));
    feed = room;
    room.listeners.add(this);
    if (room.listeners.length == 1) {
      await room.receiver.start(args);
    } else if (room.ready) {
      onReady?.call();
    }
  }

  @override
  Future<void> stop() async {
    final room = feed;
    if (room == null) return;
    feed = null;
    room.listeners.remove(this);
    if (room.listeners.isEmpty) {
      pool._rooms.remove(room.id);
      await room.receiver.stop();
    }
  }
}
