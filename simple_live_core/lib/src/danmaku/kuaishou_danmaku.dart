import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/padded_block_cipher/padded_block_cipher_impl.dart';
import 'package:pointycastle/paddings/pkcs7.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/web_socket_util.dart';
import 'package:simple_live_core/src/danmaku/kuaishou_emoji_assets.dart';

const _kuaishouAesKey = 'PPbzKKL7NB15leYy';
const _kuaishouAesIv = 'JRODKJiolJ9xqso0';

typedef KuaishouDanmakuCredentialResolver = Future<KuaishouDanmakuArgs?>
    Function();

class KuaishouDanmakuArgs {
  final String roomId;
  final String liveStreamId;
  final String token;
  final List<String> websocketUrls;
  final String pageId;
  final String expTag;
  final String attach;
  final String cookie;
  final String userAgent;
  final KuaishouDanmakuCredentialResolver? credentialResolver;

  KuaishouDanmakuArgs({
    required this.roomId,
    required this.liveStreamId,
    required this.token,
    required this.websocketUrls,
    required this.pageId,
    this.expTag = '',
    this.attach = '',
    this.cookie = '',
    this.credentialResolver,
    this.userAgent =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
  });

  bool get hasConnectionInfo =>
      liveStreamId.isNotEmpty && token.isNotEmpty && websocketUrls.isNotEmpty;

  KuaishouDanmakuArgs copyWith({
    String? roomId,
    String? liveStreamId,
    String? token,
    List<String>? websocketUrls,
    String? pageId,
    String? expTag,
    String? attach,
    String? cookie,
    String? userAgent,
    KuaishouDanmakuCredentialResolver? credentialResolver,
  }) {
    return KuaishouDanmakuArgs(
      roomId: roomId ?? this.roomId,
      liveStreamId: liveStreamId ?? this.liveStreamId,
      token: token ?? this.token,
      websocketUrls: websocketUrls ?? this.websocketUrls,
      pageId: pageId ?? this.pageId,
      expTag: expTag ?? this.expTag,
      attach: attach ?? this.attach,
      cookie: cookie ?? this.cookie,
      userAgent: userAgent ?? this.userAgent,
      credentialResolver: credentialResolver ?? this.credentialResolver,
    );
  }

  @override
  String toString() {
    return json.encode({
      "roomId": roomId,
      "liveStreamId": liveStreamId,
      "token": token.isEmpty ? "" : "***",
      "websocketUrls": websocketUrls,
      "pageId": pageId,
      "expTag": expTag,
      "attach": attach,
      "cookie": cookie.isEmpty ? "" : "***",
      "userAgent": userAgent,
    });
  }
}

enum KuaishouDanmakuStatus {
  idle,
  connecting,
  connected,
  reconnecting,
  refreshingCredentials,
  waitingForCooldown,
  credentialUnavailable,
  credentialRetryExhausted,
  reconnectExhausted,
}

class KuaishouDanmaku extends LiveDanmaku {
  KuaishouDanmaku({
    WebSocketConnector? connector,
    WebSocketRetryTimerFactory? socketRetryTimerFactory,
    WebSocketRetryTimerFactory? credentialRetryTimerFactory,
    this.credentialRetryDelay = const Duration(seconds: 5),
    this.credentialCooldownCheck,
    this.maxCredentialRetryAttempts = _kMaxCredentialRetryAttempts,
    this.maxCredentialRetryDuration = _kMaxCredentialRetryDuration,
    DateTime Function()? credentialRetryNow,
    this.autoRefreshEmoji = true,
  })  : _connector = connector,
        _socketRetryTimerFactory = socketRetryTimerFactory,
        _credentialRetryTimerFactory =
            credentialRetryTimerFactory ?? _defaultCredentialRetryTimer,
        _credentialNow = credentialRetryNow ?? DateTime.now {
    heartbeatTime = 20 * 1000;
    _maybeRefreshEmoji();
  }

  static const int _kMaxCredentialRetryAttempts = 10;
  static const Duration _kMaxCredentialRetryDuration = Duration(seconds: 180);
  static const int _kMaxCredentialRetryBackoffFactor = 6;
  static const int _kMaxCredentialRefreshAttempts = 3;
  static const Duration _kCooldownPollInterval = Duration(seconds: 5);

  /// 全局只拉取一次最新表情映射（进程内）；cookie 变化（用户登录
  /// 后带 cookie 再刷一次）除外。失败静默走内置表。
  static bool _emojiRefreshStarted = false;
  static String? _lastRefreshCookie;

  void _maybeRefreshEmoji([String? cookie]) {
    if (!autoRefreshEmoji) return;
    final effective = (cookie == null || cookie.isEmpty) ? null : cookie;
    if (_emojiRefreshStarted && effective == _lastRefreshCookie) {
      return;
    }
    _emojiRefreshStarted = true;
    _lastRefreshCookie = effective;
    unawaited(refreshKuaishouEmoji(cookie: effective));
  }

  final WebSocketConnector? _connector;
  final WebSocketRetryTimerFactory? _socketRetryTimerFactory;
  final WebSocketRetryTimerFactory _credentialRetryTimerFactory;
  final Duration credentialRetryDelay;

  /// True while the request coordinator is holding credential traffic.
  final bool Function()? credentialCooldownCheck;

  /// Bounds a credential acquisition episode, excluding cooldown waits.
  final int maxCredentialRetryAttempts;
  final Duration maxCredentialRetryDuration;
  final bool autoRefreshEmoji;
  final DateTime Function() _credentialNow;

  /// Transport and credential recovery state for the current room.
  KuaishouDanmakuStatus get status => _status;
  KuaishouDanmakuStatus _status = KuaishouDanmakuStatus.idle;
  void Function(KuaishouDanmakuStatus status)? onStatusChanged;

  WebScoketUtils? webScoketUtils;
  KuaishouDanmakuArgs? danmakuArgs;
  Timer? _credentialRetryTimer;
  CoreCancellationToken? _credentialRequest;
  KuaishouDanmakuCredentialResolver? _credentialResolver;
  int _startGeneration = 0;
  bool _credentialRetryNotified = false;
  bool _refreshingAfterDisconnect = false;
  int _credentialRetryAttempts = 0;
  int _credentialRefreshAttempts = 0;
  DateTime? _credentialDeadline;
  DateTime? _credentialPausedAt;

  static Timer _defaultCredentialRetryTimer(
    Duration delay,
    void Function() callback,
  ) {
    return Timer(delay, callback);
  }

  @override
  Future start(dynamic args) async {
    final generation = _resetRoom();
    if (args == null) {
      _setStatus(KuaishouDanmakuStatus.idle);
      return;
    }
    if (args is! KuaishouDanmakuArgs) {
      _report(
        generation,
        KuaishouDanmakuStatus.credentialUnavailable,
        "快手弹幕凭证尚未就绪，请稍后刷新直播间重试",
      );
      return;
    }

    danmakuArgs = args;
    _credentialResolver = args.credentialResolver;
    _maybeRefreshEmoji(args.cookie);
    if (!args.hasConnectionInfo) {
      await _resolveCredentials(generation);
      return;
    }
    await _connect(args, generation);
  }

  Future<void> _resolveCredentials(
    int generation, {
    DateTime? scheduledAt,
  }) async {
    if (generation != _startGeneration) return;
    final resolver = _credentialResolver;
    if (resolver == null) {
      _report(
        generation,
        KuaishouDanmakuStatus.credentialUnavailable,
        "快手弹幕凭证尚未就绪，请稍后刷新直播间重试",
      );
      return;
    }
    final now = _credentialNow();
    if (credentialCooldownCheck?.call() ?? false) {
      _pauseCredentialRetry(generation, scheduledAt ?? now);
      return;
    }

    final pausedAt = _credentialPausedAt;
    _credentialPausedAt = null;
    final deadline = _credentialDeadline;
    if (deadline != null && pausedAt != null) {
      _credentialDeadline = deadline.add(now.difference(pausedAt));
    }
    _credentialDeadline ??= now.add(maxCredentialRetryDuration);
    final remaining = _credentialDeadline!.difference(now);
    if (remaining <= Duration.zero ||
        _credentialRetryAttempts >= maxCredentialRetryAttempts ||
        (_refreshingAfterDisconnect &&
            _credentialRefreshAttempts >= _kMaxCredentialRefreshAttempts)) {
      _reportCredentialRetryExhausted(generation);
      return;
    }
    _setStatus(KuaishouDanmakuStatus.refreshingCredentials);
    if (generation != _startGeneration) return;
    final cancellation = CoreCancellationToken();
    _credentialRequest = cancellation;
    final canceled = Completer<KuaishouDanmakuArgs?>();
    cancellation.addListener(() => canceled.complete(null));
    KuaishouDanmakuArgs? resolved;
    try {
      resolved = await Future.any([
        KuaishouRequestTrace.runCredentialRequest(cancellation, resolver),
        canceled.future,
      ]).timeout(remaining);
    } on KuaishouSessionResetError {
      _report(
        generation,
        KuaishouDanmakuStatus.credentialUnavailable,
        "快手弹幕凭证会话已失效，请刷新直播间重试",
      );
      return;
    } on KuaishouCooldownError {
      _pauseCredentialRetry(generation, now);
      return;
    } catch (error) {
      if (generation != _startGeneration) return;
      if (credentialCooldownCheck?.call() ?? false) {
        _pauseCredentialRetry(generation, now);
        return;
      }
      CoreLog.error(error);
    } finally {
      cancellation.cancel();
      if (identical(_credentialRequest, cancellation)) {
        _credentialRequest = null;
      }
    }
    if (generation != _startGeneration) return;
    if (_refreshingAfterDisconnect) _credentialRefreshAttempts += 1;
    if (resolved != null && resolved.hasConnectionInfo) {
      danmakuArgs = resolved;
      await _connect(resolved, generation);
      return;
    }

    _credentialRetryAttempts += 1;
    if (_credentialRetryAttempts >= maxCredentialRetryAttempts ||
        (_refreshingAfterDisconnect &&
            _credentialRefreshAttempts >= _kMaxCredentialRefreshAttempts)) {
      _reportCredentialRetryExhausted(generation);
      return;
    }
    final factor =
        _credentialRetryAttempts.clamp(1, _kMaxCredentialRetryBackoffFactor);
    final delay = credentialRetryDelay * factor;
    final budget = _credentialDeadline!.difference(_credentialNow());
    if (budget <= Duration.zero) {
      _reportCredentialRetryExhausted(generation);
      return;
    }
    _armCredentialRetryTimer(generation, delay < budget ? delay : budget);
  }

  void _pauseCredentialRetry(int generation, DateTime pausedAt) {
    if (generation != _startGeneration) return;
    _credentialPausedAt ??= pausedAt;
    if (_status != KuaishouDanmakuStatus.waitingForCooldown) {
      _credentialRetryNotified = false;
    }
    _setStatus(KuaishouDanmakuStatus.waitingForCooldown);
    _armCredentialRetryTimer(generation, _kCooldownPollInterval);
  }

  void _armCredentialRetryTimer(int generation, Duration delay) {
    if (generation != _startGeneration || _credentialRetryTimer != null) return;
    final scheduledAt = _credentialNow();
    late final Timer timer;
    timer = _credentialRetryTimerFactory(delay, () {
      if (generation != _startGeneration ||
          !identical(_credentialRetryTimer, timer)) {
        return;
      }
      _credentialRetryTimer = null;
      unawaited(_resolveCredentials(generation, scheduledAt: scheduledAt));
    });
    _credentialRetryTimer = timer;
    if (!_credentialRetryNotified) {
      _credentialRetryNotified = true;
      onClose?.call(_status == KuaishouDanmakuStatus.waitingForCooldown
          ? "快手请求过快，冷却结束后将自动重试弹幕连接"
          : "快手弹幕凭证尚未就绪，正在自动重试");
    }
  }

  void _reportCredentialRetryExhausted(int generation) {
    _report(
      generation,
      KuaishouDanmakuStatus.credentialRetryExhausted,
      "快手弹幕凭证持续获取失败，已停止自动重试，请刷新直播间重试",
    );
  }

  void _setStatus(KuaishouDanmakuStatus value) {
    if (_status == value) return;
    _status = value;
    onStatusChanged?.call(value);
  }

  void _report(int generation, KuaishouDanmakuStatus value, String message) {
    if (generation != _startGeneration) return;
    _setStatus(value);
    if (generation == _startGeneration) onClose?.call(message);
  }

  Future<void> _connect(
    KuaishouDanmakuArgs args,
    int generation,
  ) async {
    if (generation != _startGeneration) {
      return;
    }
    _credentialDeadline = null;
    _credentialPausedAt = null;
    _credentialRetryAttempts = 0;
    _credentialRetryNotified = false;
    _setStatus(KuaishouDanmakuStatus.connecting);
    if (generation != _startGeneration) return;
    webScoketUtils?.close();

    final socket = WebScoketUtils(
      url: args.websocketUrls.first,
      backupUrls: args.websocketUrls.skip(1).toList(),
      heartBeatTime: heartbeatTime,
      headers: {
        "User-Agent": args.userAgent,
        "Origin": "https://live.kuaishou.com",
        "Referer": "https://live.kuaishou.com/u/${args.roomId}",
        if (args.cookie.isNotEmpty) "Cookie": args.cookie,
      },
      onMessage: (data) {
        if (generation == _startGeneration) decodeMessage(data);
      },
      onReady: () {
        if (generation != _startGeneration) return;
        _setStatus(KuaishouDanmakuStatus.connected);
        if (generation != _startGeneration) return;
        onReady?.call();
        if (generation == _startGeneration) joinRoom();
      },
      onHeartBeat: () {
        if (generation == _startGeneration) heartbeat();
      },
      onReconnect: () {
        _report(
          generation,
          KuaishouDanmakuStatus.reconnecting,
          "与服务器断开连接，正在尝试重连",
        );
      },
      onClose: (error) {
        if (generation == _startGeneration) {
          onClose?.call("服务器连接失败$error");
        }
      },
      onGiveUp: () => _handleConnectionGivenUp(generation),
      // Error frames and heartbeat acknowledgements can precede another
      // registration failure. Reset the budget only after a valid feed.
      resetReconnectOnMessage: false,
      connector: _connector,
      retryTimerFactory: _socketRetryTimerFactory,
    );
    webScoketUtils = socket;
    await socket.connect();
  }

  void _handleConnectionGivenUp(int generation) {
    if (generation != _startGeneration) return;
    webScoketUtils = null;
    if (_credentialResolver == null ||
        _credentialRefreshAttempts >= _kMaxCredentialRefreshAttempts) {
      _report(
        generation,
        KuaishouDanmakuStatus.reconnectExhausted,
        "与弹幕服务器连接失败，已停止自动重连",
      );
      return;
    }
    _refreshingAfterDisconnect = true;
    _report(
      generation,
      KuaishouDanmakuStatus.refreshingCredentials,
      "弹幕连接失败，正在刷新凭证重试",
    );
    unawaited(_resolveCredentials(generation));
  }

  int _resetRoom() {
    final generation = ++_startGeneration;
    _credentialRetryTimer?.cancel();
    _credentialRetryTimer = null;
    _credentialRequest?.cancel();
    _credentialRequest = null;
    _credentialResolver = null;
    _credentialRetryNotified = false;
    _refreshingAfterDisconnect = false;
    _credentialRetryAttempts = 0;
    _credentialRefreshAttempts = 0;
    _credentialDeadline = null;
    _credentialPausedAt = null;
    webScoketUtils?.close();
    webScoketUtils = null;
    danmakuArgs = null;
    return generation;
  }

  @override
  Future stop() async {
    _resetRoom();
    onMessage = null;
    onClose = null;
    onReady = null;
    final statusChanged = onStatusChanged;
    onStatusChanged = null;
    if (_status != KuaishouDanmakuStatus.idle) {
      _status = KuaishouDanmakuStatus.idle;
      statusChanged?.call(_status);
    }
  }

  void joinRoom() {
    final args = danmakuArgs;
    if (args == null) {
      return;
    }
    // reconnectCount (3) and lastErrorCode (4) are proto3 defaults.
    final payload = _KuaishouProtoWriter()
      ..writeString(1, args.token)
      ..writeString(2, args.liveStreamId)
      ..writeString(5, args.expTag)
      ..writeString(6, args.attach)
      ..writeString(7, args.pageId);
    webScoketUtils?.sendMessage(_encodeSocketMessage(200, payload.takeBytes()));
  }

  @override
  void heartbeat() {
    final payload = _KuaishouProtoWriter()
      ..writeVarintField(1, DateTime.now().millisecondsSinceEpoch);
    webScoketUtils?.sendMessage(_encodeSocketMessage(1, payload.takeBytes()));
  }

  void decodeMessage(dynamic data) {
    try {
      if (data is ByteBuffer) {
        data = data.asUint8List();
      }
      if (data is! List<int>) {
        return;
      }

      final socketMessage = _decodeSocketMessage(data);
      var payload = socketMessage.payload;
      if (payload.isEmpty) {
        return;
      }
      if (socketMessage.compressionType == 2) {
        payload = gzip.decode(payload);
      } else if (socketMessage.compressionType == 3) {
        payload = decryptAesPayload(payload);
      }

      switch (socketMessage.payloadType) {
        case 103:
          final error = _decodeError(payload);
          if (error.isNotEmpty) {
            webScoketUtils?.reconnect();
            onClose?.call(error);
          }
          break;
        case 310:
          final socket = webScoketUtils;
          _decodeFeedPush(payload);
          socket?.resetReconnectBudget();
          break;
      }
    } catch (e) {
      CoreLog.error(e);
    }
  }

  static Uint8List decryptAesPayload(List<int> payload) {
    if (payload.isEmpty || payload.length % 16 != 0) {
      throw const FormatException(
        'Invalid Kuaishou AES payload block length',
      );
    }
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    )..init(
        false,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>,
            CipherParameters?>(
          ParametersWithIV<KeyParameter>(
            KeyParameter(Uint8List.fromList(utf8.encode(_kuaishouAesKey))),
            Uint8List.fromList(utf8.encode(_kuaishouAesIv)),
          ),
          null,
        ),
      );
    return cipher.process(Uint8List.fromList(payload));
  }

  Uint8List _encodeSocketMessage(int payloadType, List<int> payload) {
    final writer = _KuaishouProtoWriter()
      ..writeVarintField(1, payloadType)
      ..writeBytes(3, payload);
    return writer.takeBytes();
  }

  _KuaishouSocketMessage _decodeSocketMessage(List<int> data) {
    final reader = _KuaishouProtoReader(data);
    var payloadType = 0;
    var compressionType = 0;
    var payload = <int>[];
    reader.readFields((fieldNumber, wireType) {
      if (fieldNumber == 1 && wireType == 0) {
        payloadType = reader.readVarint();
      } else if (fieldNumber == 2 && wireType == 0) {
        compressionType = reader.readVarint();
      } else if (fieldNumber == 3 && wireType == 2) {
        payload = reader.readBytes();
      } else {
        reader.skip(wireType);
      }
    });
    return _KuaishouSocketMessage(
      payloadType: payloadType,
      compressionType: compressionType,
      payload: payload,
    );
  }

  String _decodeError(List<int> payload) {
    final reader = _KuaishouProtoReader(payload);
    var code = 0;
    var message = '';
    reader.readFields((fieldNumber, wireType) {
      if (fieldNumber == 1 && wireType == 0) {
        code = reader.readVarint();
      } else if (fieldNumber == 2 && wireType == 2) {
        message = reader.readString();
      } else {
        reader.skip(wireType);
      }
    });
    if (message.isEmpty && code == 0) {
      return '';
    }
    return message.isEmpty ? "快手弹幕错误：$code" : "快手弹幕错误：$message";
  }

  void _decodeFeedPush(List<int> payload) {
    final generation = _startGeneration;
    final reader = _KuaishouProtoReader(payload);
    reader.readFields((fieldNumber, wireType) {
      if (fieldNumber == 5 && wireType == 2) {
        final message = _decodeCommentFeed(reader.readBytes());
        if (message != null && generation == _startGeneration) {
          onMessage?.call(message);
        }
      } else {
        reader.skip(wireType);
      }
    });
  }

  LiveMessage? _decodeCommentFeed(List<int> payload) {
    final reader = _KuaishouProtoReader(payload);
    var userName = '';
    var content = '';
    var color = LiveMessageColor.white;
    var hidden = false;

    reader.readFields((fieldNumber, wireType) {
      if (fieldNumber == 2 && wireType == 2) {
        userName = _decodeSimpleUserInfo(reader.readBytes());
      } else if (fieldNumber == 3 && wireType == 2) {
        content = reader.readString();
      } else if (fieldNumber == 6 && wireType == 2) {
        color = _parseColor(reader.readString());
      } else if (fieldNumber == 7 && wireType == 0) {
        hidden = reader.readVarint() == 2;
      } else {
        reader.skip(wireType);
      }
    });

    if (hidden || content.isEmpty) {
      return null;
    }

    // 上游可能把文本截断在表情 token 中间，先去掉尾部残片再切 spans，
    // 保证 message 与 spans 一致（列表与弹幕层显示相同内容）。
    final text = _stripTruncatedEmojiTail(content);
    if (text.isEmpty) {
      return null;
    }

    final spans = _buildEmojiSpans(text);
    final imageUrls = spans
        .where((item) => item.isImage)
        .map((item) => item.imageUrl!.trim())
        .toSet()
        .toList();

    return LiveMessage(
      type: LiveMessageType.chat,
      userName: userName,
      message: text,
      color: color,
      imageUrls: imageUrls.isEmpty ? null : imageUrls,
      spans: spans.isEmpty ? null : spans,
    );
  }

  /// 把弹幕文本中的 `[表情名]` token 转成图文混合片段；
  /// 未命中 [kuaishouEmojiAssets] 的方括号文本保持原样，避免误伤普通文本。
  static final RegExp _kuaishouEmojiPattern = RegExp(r'\[[^\[\]\r\n]{1,64}\]');
  static final Set<String> _reportedUnknownEmojiTokens = <String>{};

  /// 尾部截断残片：按字节切断时可能落在 UTF-8 序列中间，
  /// `utf8.decode(allowMalformed: true)` 会留下若干 U+FFFD。
  static final RegExp _trailingReplacementChars = RegExp('�+\$');

  /// 尾部截断残片的长度上限（不含 `[`），超过则视为普通文本不删。
  ///
  /// 两张词库 + 别名共 273 个 token，表情名长度分布为 1 字 ×25、2 字 ×156、
  /// 3 字 ×64、4 字 ×25、5 字 ×1、6 字 ×2，即实测最长 6 字：真正被截断的
  /// 残片一定很短。这个上限用来兜住误判的破坏力——没有它，
  /// `substring(0, open)` 会删掉长度不受限的尾巴，例如
  /// `主播这个操作[笑死我了哈哈哈哈哈` 会连着 `[` 一起丢掉 10 个字符。
  static const int _kMaxTruncatedEmojiResidue = 8;

  /// 去掉尾部被截断的表情 token 残片（如 `[奸笑][奸` 的 `[奸`）。
  ///
  /// 上游（服务端或发送方客户端）会在 token 中间截断文本，残片缺少 `]`
  /// 无法匹配 [_kuaishouEmojiPattern]，会原样渲染成 `[`、`[奸` 之类的乱码。
  /// 只要末尾存在未闭合的 `[`，且其后（去掉尾部 U+FFFD）不超过
  /// [_kMaxTruncatedEmojiResidue] 个字符，就无条件丢弃这段残片——不再校验
  /// 它是否为已知表情名的前缀，因为新上线、本地词库还没收录的表情永远过不了
  /// 前缀校验，残片会漏到界面上。
  ///
  /// 代价是明确接受误判：用户自己打出的、结尾带未闭合 `[` 的短文本
  /// （如 `你猜[`）也会被删掉。这是有意的取舍，破坏范围由上限兜住。
  static String _stripTruncatedEmojiTail(String content) {
    final open = content.lastIndexOf('[');
    if (open < 0 || content.indexOf(']', open) >= 0) {
      // 没有未闭合的 `[`，说明尾部不是被切断的 token。
      return content;
    }
    final residue =
        content.substring(open + 1).replaceFirst(_trailingReplacementChars, '');
    if (residue.length > _kMaxTruncatedEmojiResidue) {
      return content;
    }
    return content.substring(0, open);
  }

  List<LiveMessageSpan> _buildEmojiSpans(String content) {
    final spans = <LiveMessageSpan>[];
    var start = 0;
    for (final match in _kuaishouEmojiPattern.allMatches(content)) {
      if (match.start > start) {
        spans.add(LiveMessageSpan.text(content.substring(start, match.start)));
      }
      final token = match.group(0)!;
      final url = resolveKuaishouEmoji(token);
      if (url != null) {
        spans.add(LiveMessageSpan.image(url, fallbackText: token));
      } else {
        spans.add(LiveMessageSpan.text(token));
        if (_reportedUnknownEmojiTokens.add(token)) {
          CoreLog.d('快手未映射表情 token: $token');
        }
      }
      start = match.end;
    }
    if (start < content.length) {
      spans.add(LiveMessageSpan.text(content.substring(start)));
    }
    return spans;
  }

  String _decodeSimpleUserInfo(List<int> payload) {
    final reader = _KuaishouProtoReader(payload);
    var userName = '';
    reader.readFields((fieldNumber, wireType) {
      if (fieldNumber == 2 && wireType == 2) {
        userName = reader.readString();
      } else {
        reader.skip(wireType);
      }
    });
    return userName;
  }

  LiveMessageColor _parseColor(String value) {
    final colorText = value.trim().replaceFirst('#', '');
    if (colorText.length == 6) {
      final colorValue = int.tryParse(colorText, radix: 16);
      if (colorValue != null) {
        return LiveMessageColor.numberToColor(colorValue);
      }
    }
    return LiveMessageColor.white;
  }
}

class _KuaishouSocketMessage {
  final int payloadType;
  final int compressionType;
  final List<int> payload;

  _KuaishouSocketMessage({
    required this.payloadType,
    required this.compressionType,
    required this.payload,
  });
}

class _KuaishouProtoWriter {
  final BytesBuilder _builder = BytesBuilder(copy: false);

  void writeVarintField(int fieldNumber, int value) {
    _writeVarint((fieldNumber << 3) | 0);
    _writeVarint(value);
  }

  void writeString(int fieldNumber, String value) {
    if (value.isEmpty) {
      return;
    }
    writeBytes(fieldNumber, utf8.encode(value));
  }

  void writeBytes(int fieldNumber, List<int> value) {
    _writeVarint((fieldNumber << 3) | 2);
    _writeVarint(value.length);
    _builder.add(value);
  }

  void _writeVarint(int value) {
    var current = value;
    while (current >= 0x80) {
      _builder.addByte((current & 0x7f) | 0x80);
      current >>= 7;
    }
    _builder.addByte(current);
  }

  Uint8List takeBytes() => _builder.takeBytes();
}

class _KuaishouProtoReader {
  final List<int> _data;
  int _offset = 0;

  _KuaishouProtoReader(List<int> data) : _data = data;

  void readFields(void Function(int fieldNumber, int wireType) onField) {
    while (_offset < _data.length) {
      final tag = readVarint();
      if (tag == 0) {
        return;
      }
      onField(tag >> 3, tag & 0x07);
    }
  }

  int readVarint() {
    var shift = 0;
    var result = 0;
    while (_offset < _data.length) {
      final byte = _data[_offset++];
      result |= (byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) {
        return result;
      }
      shift += 7;
      if (shift > 63) {
        throw FormatException("Invalid protobuf varint");
      }
    }
    throw FormatException("Unexpected protobuf EOF");
  }

  List<int> readBytes() {
    final length = readVarint();
    final end = _offset + length;
    if (end > _data.length) {
      throw FormatException("Unexpected protobuf bytes EOF");
    }
    final result = _data.sublist(_offset, end);
    _offset = end;
    return result;
  }

  String readString() {
    return utf8.decode(readBytes(), allowMalformed: true);
  }

  void skip(int wireType) {
    switch (wireType) {
      case 0:
        readVarint();
        break;
      case 1:
        _offset += 8;
        break;
      case 2:
        final length = readVarint();
        _offset += length;
        break;
      case 5:
        _offset += 4;
        break;
      default:
        throw FormatException("Unsupported protobuf wire type: $wireType");
    }
    if (_offset > _data.length) {
      throw FormatException("Unexpected protobuf skip EOF");
    }
  }
}
