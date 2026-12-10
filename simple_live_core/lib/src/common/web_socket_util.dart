import 'dart:async';
import 'dart:math';

import 'package:web_socket_channel/io.dart';

enum SocketStatus { connected, failed, closed }

abstract interface class WebSocketConnection {
  Future<void> get ready;
  Stream<dynamic> get stream;
  void add(dynamic message);
  Future<void> close();
}

typedef WebSocketConnector = FutureOr<WebSocketConnection> Function(
  String url,
  Map<String, dynamic>? headers,
);
typedef WebSocketRetryTimerFactory = Timer Function(
  Duration delay,
  void Function() callback,
);

class _IoWebSocketConnection implements WebSocketConnection {
  final IOWebSocketChannel channel;

  _IoWebSocketConnection(this.channel);

  @override
  Future<void> get ready => channel.ready;

  @override
  Stream<dynamic> get stream => channel.stream;

  @override
  void add(dynamic message) => channel.sink.add(message);

  @override
  Future<void> close() async {
    await channel.sink.close();
  }
}

class WebScoketUtils {
  SocketStatus status = SocketStatus.closed;

  /// 链接
  final String url;

  /// 备用链接
  final String? backupUrl;

  /// 备用链接列表
  final List<String> backupUrls;

  /// 心跳时间
  final int heartBeatTime;

  /// 接收到信息
  final Function(dynamic)? onMessage;

  /// 连接关闭
  final Function(String msg)? onClose;

  /// 尝试重连
  final Function()? onReconnect;

  /// 重连次数耗尽、彻底放弃连接时回调（与 [onClose] 的"重连超过最大次数"
  /// 消息同时触发）。调用方可在此时刷新凭证后重建连接。
  final Function()? onGiveUp;

  /// 准备就绪
  final Function()? onReady;

  /// 心跳
  final Function()? onHeartBeat;

  /// 候选地址连接失败（还没成功连上过任何一个地址，且还会继续重试）时回调。
  ///
  /// 与 [onClose] 的分工：[onClose] 表示用户能感知的连接状态变化，即成功连接
  /// 之后断开、或重连次数耗尽；候选地址轮询中的单次失败（例如候选池里有已
  /// 关闭的端口）属于实现细节，直接走 [onClose] 会让界面在几秒后连接成功时
  /// 已经显示了一条误报的"服务器连接失败"。
  ///
  /// 未提供时保持旧行为（仍走 [onClose]），以免影响既有调用方。
  final Function(String msg)? onConnectAttemptFailed;

  /// 读侧静默超时：连续这么久没有收到任何服务端帧就主动重连。
  ///
  /// 弹幕服务器存在"半开"状态：TCP/WS 未断开、心跳照常发送、status 仍是
  /// [SocketStatus.connected]，但服务端不再下发任何帧。这种状态下本工具既不
  /// 报错也不重连，表现为弹幕停止更新且不会自行恢复，只能主动判定静默并断开
  /// 重建。
  ///
  /// 默认 [Duration.zero] 表示不启用，保持既有调用方行为不变。
  final Duration rxIdleTimeout;

  /// 读侧静默超时触发了主动重连（诊断用，可为 null）。
  final Function(Duration idle)? onRxIdle;

  /// 候选地址连接失败后的重试间隔。
  ///
  /// 与 [reconnectDelay] 分开是有意的：候选地址轮询（还没成功连上过任何一个
  /// 地址）本质是"找可用端口"，不是"线路断了"，用 5 秒起步的指数退避会让
  /// 首屏白白多等十几秒甚至几十秒。给了本值时，**首次连上之前**的失败一律用
  /// 这个短间隔快速轮换；真正连上过之后断开，仍走 [reconnectDelay] 的退避，
  /// 不会因为疯狂重试去打爆故障中的服务器。
  ///
  /// 默认 null = 沿用 [reconnectDelay]，保持既有调用方行为不变。
  final Duration? attemptRetryDelay;

  /// 重连退避的上限；null（默认）表示不退避、始终用 [reconnectDelay]，
  /// 保持既有调用方的固定间隔行为。
  ///
  /// 给了本值时，实际等待 = [reconnectDelay] 按失败次数指数增长，但不超过它。
  final Duration? maxReconnectDelay;

  /// 置位后，下一次 [_scheduleReconnect] 不触发 [onReconnect]。
  ///
  /// 用于"链路正常但长时间没有下行数据"的主动刷新：这种重建属于维护动作，
  /// 不需要在弹幕流里提示"与服务器断开连接"。
  bool _suppressNextReconnectNotice = false;

  /// 请求头
  Map<String, dynamic>? headers;

  final WebSocketConnector _connector;
  final WebSocketRetryTimerFactory _retryTimerFactory;

  /// 单个候选地址的连接超时时间。
  ///
  /// 注意：本值只被传给 `IOWebSocketChannel.connect`，而它**只约束 TCP 建连**，
  /// 管不住 WebSocket 握手。握手的超时见 [handshakeTimeout]。
  final Duration connectTimeout;

  /// 「连接建立阶段」的整体超时：从发起连接到 [WebSocketConnection.ready] 完成。
  ///
  /// 为什么必须有它：[connectTimeout] 只覆盖 TCP 三次握手，服务端接受了 TCP
  /// 却一直不回 WebSocket 升级响应时（被中间设备吞包、非常规端口被半封），
  /// `ready` 既不完成也不报错——实测传 3s 超时、静默等 12s，`ready` 依旧悬挂。
  /// 这里一旦悬挂，[onReady]、[onClose]、[onConnectAttemptFailed] 一个都不会触发，
  /// 重连不会排期，读侧看门狗 [rxIdleTimeout] 也还没启动（它在 [_ready] 里才启动），
  /// 于是界面永久停在"正在连接弹幕服务器"，既不恢复也不报错。
  ///
  /// 超时后按"这个候选地址不行"处理，继续试下一个，而不是无限等下去。
  ///
  /// null（默认）= 取 [connectTimeout] 的两倍（TCP 建连 + 握手各留一份预算）；
  /// 传 [Duration.zero] 表示显式关闭这道保护。
  final Duration? handshakeTimeout;

  /// 是否随机化候选地址顺序。
  final bool shuffleUrls;

  /// 每轮最多尝试的候选地址数量，null 表示全部尝试。
  final int? maxConnectAttempts;

  /// 连接断开后的重连间隔。
  final Duration reconnectDelay;

  WebScoketUtils({
    required this.url,
    required this.heartBeatTime,
    this.onMessage,
    this.onClose,
    this.onReconnect,
    this.onGiveUp,
    this.onReady,
    this.onHeartBeat,
    this.onConnectAttemptFailed,
    this.headers,
    this.backupUrl,
    this.backupUrls = const [],
    WebSocketConnector? connector,
    WebSocketRetryTimerFactory? retryTimerFactory,
    this.connectTimeout = const Duration(seconds: 10),
    this.handshakeTimeout,
    this.shuffleUrls = false,
    this.maxConnectAttempts,
    this.reconnectDelay = const Duration(seconds: 5),
    this.attemptRetryDelay,
    this.maxReconnectTime = 5,
    this.rxIdleTimeout = Duration.zero,
    this.onRxIdle,
    this.maxReconnectDelay,
  })  : _connector = connector ??
            ((url, headers) => _IoWebSocketConnection(
                  IOWebSocketChannel.connect(
                    url,
                    connectTimeout: connectTimeout,
                    headers: headers,
                  ),
                )),
        _retryTimerFactory = retryTimerFactory ?? _defaultRetryTimer;

  WebSocketConnection? webSocket;
  Timer? heartBeatTimer;
  Timer? _rxIdleTimer;

  /// 最近一次收到服务端帧（或连接就绪）的时刻，用于 [rxIdleTimeout] 判定。
  DateTime? _lastRxAt;

  /// 当前（或最近一次尝试的）候选地址；连接成功后即为正在使用的地址。
  String? activeUrl;

  /// 重连次数
  int reconnectTime = 0;
  Timer? reconnectTimer;

  /// 最大重连次数
  int maxReconnectTime;

  StreamSubscription<dynamic>? streamSubscription;
  bool _manuallyClosed = true;
  bool _disconnectHandled = false;

  /// 本实例是否真正就绪过（[_ready] 被调用过）。
  ///
  /// 用来区分"还在找可用地址"和"连上过之后断了"，两者的重试节奏不该一样，
  /// 见 [attemptRetryDelay]。
  bool _everReady = false;
  int _nextUrlIndex = 0;
  int _connectionGeneration = 0;
  List<String> _activeConnectUrls = const [];

  static Timer _defaultRetryTimer(
    Duration delay,
    void Function() callback,
  ) {
    return Timer(delay, callback);
  }

  List<String> get _connectUrls {
    final urls = <String>[url];
    if (backupUrl != null && backupUrl!.isNotEmpty) {
      urls.add(backupUrl!);
    }
    urls.addAll(backupUrls.where((item) => item.isNotEmpty));
    return urls.toSet().toList();
  }

  /// Exposes the de-duplicated candidate order for diagnostics and tests.
  List<String> get connectUrls => List.unmodifiable(_connectUrls);

  Future<void> connect({bool retry = false}) async {
    if (!retry) {
      _manuallyClosed = false;
      reconnectTime = 0;
      _nextUrlIndex = 0;
      _activeConnectUrls = _buildConnectAttemptUrls();
      reconnectTimer?.cancel();
      reconnectTimer = null;
    }
    await _teardownConnection();
    if (_manuallyClosed) {
      return;
    }
    await _connectNextUrl();
  }

  Future<void> _connectNextUrl() async {
    _rotateConnectRound();
    final urls = _activeConnectUrls.isEmpty
        ? _buildConnectAttemptUrls()
        : _activeConnectUrls;
    if (urls.isEmpty || _manuallyClosed) {
      return;
    }
    final wsurl = urls[_nextUrlIndex % urls.length];
    _nextUrlIndex += 1;
    activeUrl = wsurl;
    final generation = ++_connectionGeneration;
    _disconnectHandled = false;
    try {
      final connection = await Future<WebSocketConnection>.value(
        _connector(wsurl, headers),
      );
      if (_manuallyClosed || generation != _connectionGeneration) {
        await connection.close();
        return;
      }
      webSocket = connection;
      await _awaitReady(connection);
      if (_manuallyClosed || generation != _connectionGeneration) {
        await connection.close();
        return;
      }
      _lastRxAt = DateTime.now();
      _ready(generation);
    } catch (error, stackTrace) {
      await _handleDisconnect(
        error,
        stackTrace,
        generation: generation,
        fromConnectAttempt: true,
      );
    }
  }

  /// 等 [WebSocketConnection.ready]，并施加 [handshakeTimeout] 上限。
  ///
  /// 单独抽出来是因为这一步必须能超时：`IOWebSocketChannel.connectTimeout` 只
  /// 管 TCP，握手不返回时 `ready` 会永久悬挂（原因见 [handshakeTimeout]）。
  /// 超时抛出后由调用方按候选地址失败处理，继续试下一个。
  Future<void> _awaitReady(WebSocketConnection connection) async {
    final limit = effectiveHandshakeTimeout;
    if (limit <= Duration.zero) {
      await connection.ready;
      return;
    }
    await connection.ready.timeout(limit);
  }

  /// 生效的握手超时（未显式配置时 = [connectTimeout] 的两倍）。
  ///
  /// 单测观察点：断言默认值时用它，避免依赖真实时钟（毫秒级的 `Future.delayed`
  /// 在测试 isolate 里不稳定，用它判定"还没超时"会偶发误判）。
  Duration get effectiveHandshakeTimeout =>
      handshakeTimeout ?? connectTimeout * 2;

  List<String> _buildConnectAttemptUrls() {
    final urls = _connectUrls.toList();
    if (shuffleUrls) {
      urls.shuffle(Random());
      // 随机模式下把"这一轮还没试过的"排在前面。maxConnectAttempts 小于候选
      // 总数时，纯随机可能每轮都重复抽到同一批、某些候选一直试不到；排一次序
      // 就能保证连续几轮之内覆盖全部候选。
      //
      // 非随机模式不这么做：那里 maxConnectAttempts 的语义是"主地址 + 前 N 个
      // 备用"的显式偏好，且默认 null（全试），保持原有顺序。
      final fresh = urls.where((u) => !_triedUrls.contains(u)).toList();
      final stale = urls.where((u) => _triedUrls.contains(u)).toList();
      urls
        ..clear()
        ..addAll(fresh)
        ..addAll(stale);
    }
    final limited = maxConnectAttempts == null
        ? urls
        : urls.take(maxConnectAttempts!).toList();
    _triedUrls.addAll(limited);
    return limited;
  }

  /// 本实例内已经尝试过的候选地址（只在 [shuffleUrls] 下影响排序：没试过的
  /// 排前面）。全部试过之后该集合不再变化，排序退回纯随机。
  final Set<String> _triedUrls = <String>{};

  /// 一轮候选走完之后的处理。
  void _rotateConnectRound() {
    if (_activeConnectUrls.isEmpty ||
        _nextUrlIndex < _activeConnectUrls.length) {
      return;
    }
    _nextUrlIndex = 0;
    if (!shuffleUrls) {
      return;
    }
    // 开启随机时换一批样本：[maxConnectAttempts] 小于候选总数意味着一轮只能碰到
    // 其中一部分，复用同一轮的话剩下的候选永远不会被尝试。
    _activeConnectUrls = _buildConnectAttemptUrls();
  }

  /// 启动读侧静默看门狗（[rxIdleTimeout] 为 0 时不做任何事）。
  ///
  /// 用 [_retryTimerFactory] 排一个自重排的单向定时器，而不是 `Timer.periodic`：
  /// 这样测试可以驱动它，且静默判定与重连共用同一套时钟注入。
  void _startRxIdleWatchdog() {
    _rxIdleTimer?.cancel();
    _rxIdleTimer = null;
    if (rxIdleTimeout <= Duration.zero) {
      return;
    }
    _scheduleRxIdleCheck();
  }

  void _scheduleRxIdleCheck() {
    if (_manuallyClosed || rxIdleTimeout <= Duration.zero) {
      return;
    }
    var period = rxIdleTimeout ~/ 2;
    if (period < const Duration(seconds: 1)) {
      period = const Duration(seconds: 1);
    }
    if (period > const Duration(seconds: 10)) {
      period = const Duration(seconds: 10);
    }
    _rxIdleTimer = _retryTimerFactory(period, _checkRxIdle);
  }

  void _checkRxIdle() {
    _rxIdleTimer = null;
    if (_manuallyClosed || rxIdleTimeout <= Duration.zero) {
      return;
    }
    if (status != SocketStatus.connected) {
      // 连接已断开（正在重连），看门狗会在下一次 [_ready] 时重新启动。
      return;
    }
    final last = _lastRxAt;
    final idle = last == null ? Duration.zero : DateTime.now().difference(last);
    if (idle < rxIdleTimeout) {
      _scheduleRxIdleCheck();
      return;
    }
    onRxIdle?.call(idle);
    // 半开连接：链路还在、心跳照发，但服务端已经停止下发。只能主动断开重建，
    // 不能等 TCP 报错（它不会报）。
    //
    // 这里先把重连计数清零：能走到这一步说明整段静默期间连接一直是建立状态，
    // 属于定期主动刷新，不是连不上。安静的直播间可能十几分钟没有一条弹幕，
    // 若把这种刷新计入失败预算，最终会以"重连超过最大次数"永久放弃，反而
    // 造成弹幕不再更新。连不上、连上就被踢这类真故障仍然照常计数。
    reconnectTime = 0;
    _suppressNextReconnectNotice = true;
    reconnect();
  }

  void _ready(int generation) {
    status = SocketStatus.connected;
    _everReady = true;
    streamSubscription = webSocket?.stream.listen(
      receiveMessage,
      onError: (Object error, StackTrace stackTrace) {
        unawaited(
          _handleDisconnect(
            error,
            stackTrace,
            generation: generation,
          ),
        );
      },
      onDone: () {
        unawaited(
          _handleDisconnect(
            'WebSocket connection closed',
            StackTrace.current,
            generation: generation,
            notifyError: false,
          ),
        );
      },
      cancelOnError: true,
    );
    onReady?.call();
    initHeartBeat();
    _startRxIdleWatchdog();
  }

  void initHeartBeat() {
    heartBeatTimer?.cancel();
    if (heartBeatTime <= 0) {
      return;
    }
    heartBeatTimer = Timer.periodic(
      Duration(milliseconds: heartBeatTime),
      (_) => onHeartBeat?.call(),
    );
  }

  void receiveMessage(dynamic data) {
    reconnectTime = 0;
    _nextUrlIndex = 0;
    _lastRxAt = DateTime.now();
    onMessage?.call(data);
  }

  Future<void> _handleDisconnect(
    Object error,
    StackTrace? stackTrace, {
    required int generation,
    bool notifyError = true,
    bool fromConnectAttempt = false,
  }) async {
    if (_manuallyClosed ||
        generation != _connectionGeneration ||
        _disconnectHandled) {
      return;
    }
    _disconnectHandled = true;
    status = SocketStatus.failed;
    if (notifyError) {
      // 候选地址轮询中的单次失败不算"连接失败"：重连提示由 onReconnect 发出，
      // 彻底失败由"重连超过最大次数"通知，这里只交给诊断回调。
      if (fromConnectAttempt && onConnectAttemptFailed != null) {
        onConnectAttemptFailed?.call(error.toString());
      } else {
        onClose?.call(error.toString());
      }
    }
    await _teardownConnection(invalidateGeneration: false);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_manuallyClosed || reconnectTimer != null) {
      return;
    }
    if (reconnectTime >= maxReconnectTime) {
      status = SocketStatus.closed;
      onClose?.call("重连超过最大次数，与服务器断开连接");
      onGiveUp?.call();
      return;
    }
    final delay = _everReady
        ? _reconnectBackoff(reconnectTime)
        : (attemptRetryDelay ?? _reconnectBackoff(reconnectTime));
    reconnectTime += 1;
    if (_suppressNextReconnectNotice) {
      _suppressNextReconnectNotice = false;
    } else {
      onReconnect?.call();
    }
    reconnectTimer = _retryTimerFactory(delay, () {
      reconnectTimer = null;
      if (_manuallyClosed) {
        return;
      }
      unawaited(_connectNextUrl());
    });
  }

  /// 重连等待时间：按已失败次数指数增长，封顶 [maxReconnectDelay]。
  ///
  /// 固定间隔在服务器短时故障或本地网络抖动时会形成持续的重试流量；
  /// 指数退避能让长时间断线时的重连频率快速收敛，而第一次重连依旧保持
  /// [reconnectDelay] 的短延迟，不影响正常恢复速度。
  Duration _reconnectBackoff(int failures) {
    final cap = maxReconnectDelay ?? reconnectDelay;
    if (failures <= 0 || reconnectDelay <= Duration.zero) {
      return reconnectDelay;
    }
    var delay = reconnectDelay;
    for (var i = 0; i < failures; i++) {
      final next = delay * 2;
      if (next >= cap || next <= delay) {
        return cap;
      }
      delay = next;
    }
    return delay > cap ? cap : delay;
  }

  void onError(Object error, StackTrace? stackTrace) {
    unawaited(
      _handleDisconnect(
        error,
        stackTrace,
        generation: _connectionGeneration,
      ),
    );
  }

  void onDone() {
    unawaited(
      _handleDisconnect(
        'WebSocket connection closed',
        StackTrace.current,
        generation: _connectionGeneration,
        notifyError: false,
      ),
    );
  }

  void sendMessage(dynamic message) {
    if (status == SocketStatus.connected) {
      webSocket?.add(message);
    }
  }

  void close() {
    _manuallyClosed = true;
    status = SocketStatus.closed;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    reconnectTime = 0;
    _connectionGeneration += 1;
    unawaited(_teardownConnection(invalidateGeneration: false));
  }

  Future<void> _teardownConnection({bool invalidateGeneration = true}) async {
    if (invalidateGeneration) {
      _connectionGeneration += 1;
    }
    heartBeatTimer?.cancel();
    heartBeatTimer = null;
    _rxIdleTimer?.cancel();
    _rxIdleTimer = null;
    final subscription = streamSubscription;
    streamSubscription = null;
    await subscription?.cancel();
    final connection = webSocket;
    webSocket = null;
    try {
      await connection?.close();
    } catch (_) {}
  }

  void reconnect() {
    if (_manuallyClosed) {
      return;
    }
    // A caller may request a retry while the stream is still open (for
    // example, after a server-level error frame). Tear down the old stream
    // first so the retry cannot leave a half-open connection behind.
    if (_disconnectHandled) {
      return;
    }
    _disconnectHandled = true;
    status = SocketStatus.failed;
    unawaited(
      _teardownConnection(invalidateGeneration: false).then((_) {
        _scheduleReconnect();
      }),
    );
  }
}
