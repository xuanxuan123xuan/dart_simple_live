import 'dart:async';

import 'package:simple_live_core/src/common/web_socket_util.dart';
import 'package:test/test.dart';

class _FakeConnection implements WebSocketConnection {
  final StreamController<dynamic> controller = StreamController<dynamic>();
  final List<dynamic> sent = <dynamic>[];
  bool closed = false;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  Stream<dynamic> get stream => controller.stream;

  @override
  void add(dynamic message) => sent.add(message);

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _FakeTimer implements Timer {
  final void Function() callback;
  bool _active = true;
  int _tick = 0;

  _FakeTimer(this.callback);

  void fire() {
    if (!_active) return;
    _active = false;
    _tick += 1;
    callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;
}

Future<void> _flushAsync() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  test('initial failure schedules one retry and uses a backup url', () async {
    final calls = <String>[];
    final backupConnection = _FakeConnection();
    final timers = <_FakeTimer>[];
    var attempt = 0;
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      backupUrls: const ['wss://backup.test/ws'],
      heartBeatTime: 0,
      connector: (url, _) {
        calls.add(url);
        if (attempt++ == 0) throw StateError('initial failure');
        return backupConnection;
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    expect(calls, ['wss://primary.test/ws']);
    expect(timers, hasLength(1));

    timers.single.fire();
    await _flushAsync();
    expect(calls, ['wss://primary.test/ws', 'wss://backup.test/ws']);
    expect(socket.status, SocketStatus.connected);
    socket.close();
  });

  test('stream errors enter the same retry path', () async {
    final first = _FakeConnection();
    final second = _FakeConnection();
    final connections = <_FakeConnection>[first, second];
    final timers = <_FakeTimer>[];
    var index = 0;
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      backupUrls: const ['wss://backup.test/ws'],
      heartBeatTime: 0,
      connector: (_, __) => connections[index++],
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    first.controller.addError(StateError('stream failure'));
    await _flushAsync();
    expect(timers, hasLength(1));

    timers.single.fire();
    await _flushAsync();
    expect(index, 2);
    expect(socket.status, SocketStatus.connected);
    socket.close();
  });

  test('stops after the configured retry limit', () async {
    final timers = <_FakeTimer>[];
    final closeMessages = <String>[];
    var calls = 0;
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      backupUrls: const ['wss://backup.test/ws'],
      heartBeatTime: 0,
      maxReconnectTime: 2,
      connector: (_, __) {
        calls += 1;
        throw StateError('failure $calls');
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
      onClose: closeMessages.add,
    );

    await socket.connect();
    timers[0].fire();
    await _flushAsync();
    timers[1].fire();
    await _flushAsync();

    expect(calls, 3);
    expect(socket.status, SocketStatus.closed);
    expect(closeMessages.last, contains('重连超过最大次数'));
    socket.close();
  });

  test('a received message resets the retry counter', () async {
    final connection = _FakeConnection();
    final timers = <_FakeTimer>[];
    var calls = 0;
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      heartBeatTime: 0,
      connector: (_, __) {
        calls += 1;
        if (calls == 1) throw StateError('first failure');
        return connection;
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    expect(socket.reconnectTime, 1);
    timers.single.fire();
    await _flushAsync();
    connection.controller.add('hello');
    await _flushAsync();
    expect(socket.reconnectTime, 0);
    socket.close();
  });

  test('manual close cancels a pending retry', () async {
    final timers = <_FakeTimer>[];
    var calls = 0;
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      heartBeatTime: 0,
      connector: (_, __) {
        calls += 1;
        throw StateError('failure');
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    expect(timers.single.isActive, isTrue);
    socket.close();
    expect(timers.single.isActive, isFalse);
    timers.single.fire();
    await _flushAsync();
    expect(calls, 1);
  });

  test('deduplicates and limits candidate urls for one connection round',
      () async {
    final calls = <String>[];
    final timers = <_FakeTimer>[];
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      backupUrl: 'wss://backup-a.test/ws',
      backupUrls: const [
        'wss://backup-a.test/ws',
        'wss://backup-b.test/ws',
      ],
      heartBeatTime: 0,
      maxConnectAttempts: 2,
      connector: (url, _) {
        calls.add(url);
        throw StateError('failure');
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    expect(socket.connectUrls, [
      'wss://primary.test/ws',
      'wss://backup-a.test/ws',
      'wss://backup-b.test/ws',
    ]);

    await socket.connect();
    timers[0].fire();
    await _flushAsync();
    timers[1].fire();
    await _flushAsync();

    expect(calls, [
      'wss://primary.test/ws',
      'wss://backup-a.test/ws',
      'wss://primary.test/ws',
    ]);
    socket.close();
  });

  test('随机模式下换轮换样本，不漏掉被 maxConnectAttempts 截掉的地址', () async {
    final calls = <String>[];
    final timers = <_FakeTimer>[];
    // 候选共 3 个，一轮只取 2 个：旧实现里纯随机复用同一轮，第三地址可能永远试不到。
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      backupUrls: const ['wss://b2.test/ws', 'wss://b3.test/ws'],
      heartBeatTime: 0,
      shuffleUrls: true,
      maxConnectAttempts: 2,
      maxReconnectTime: 10,
      connector: (url, _) {
        calls.add(url);
        throw StateError('failure');
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    for (var i = 0; i < 3 && i < timers.length; i++) {
      timers[i].fire();
      await _flushAsync();
    }

    // 前三次之内必须把三个候选都碰一遍。
    expect(calls.take(3).toSet(), {
      'wss://primary.test/ws',
      'wss://b2.test/ws',
      'wss://b3.test/ws',
    });
    socket.close();
  });

  test('maxReconnectDelay 让重连间隔指数增长并封顶', () async {
    final delays = <Duration>[];
    final timers = <_FakeTimer>[];
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      heartBeatTime: 0,
      reconnectDelay: const Duration(seconds: 5),
      maxReconnectDelay: const Duration(seconds: 60),
      maxReconnectTime: 10,
      connector: (_, __) => throw StateError('failure'),
      retryTimerFactory: (delay, callback) {
        delays.add(delay);
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    for (var i = 0; i < 6 && i < timers.length; i++) {
      timers[i].fire();
      await _flushAsync();
    }

    expect(delays.take(4), [
      const Duration(seconds: 5),
      const Duration(seconds: 10),
      const Duration(seconds: 20),
      const Duration(seconds: 40),
    ]);
    expect(delays[4], const Duration(seconds: 60));
    expect(delays[5], const Duration(seconds: 60));
    socket.close();
  });

  test('默认不传 maxReconnectDelay 时保持固定重连间隔', () async {
    final delays = <Duration>[];
    final timers = <_FakeTimer>[];
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      heartBeatTime: 0,
      reconnectDelay: const Duration(seconds: 5),
      maxReconnectTime: 10,
      connector: (_, __) => throw StateError('failure'),
      retryTimerFactory: (delay, callback) {
        delays.add(delay);
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    for (var i = 0; i < 3 && i < timers.length; i++) {
      timers[i].fire();
      await _flushAsync();
    }

    expect(delays, hasLength(4));
    expect(delays.toSet(), {const Duration(seconds: 5)});
    socket.close();
  });

  test('读侧静默超时触发主动重建，且不冒"断开连接"提示', () async {
    final connections = <_FakeConnection>[_FakeConnection(), _FakeConnection()];
    final timers = <_FakeTimer>[];
    var notices = 0;
    var idleHits = 0;
    var calls = 0;
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      heartBeatTime: 0,
      rxIdleTimeout: const Duration(milliseconds: 1),
      onRxIdle: (_) => idleHits += 1,
      connector: (_, __) {
        final c = connections[calls % connections.length];
        calls += 1;
        return c;
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
      onReconnect: () => notices += 1,
    );

    await socket.connect();
    expect(socket.status, SocketStatus.connected);
    expect(timers, hasLength(1));
    // 故意不喂任何下行数据，等真实时间超过 rxIdleTimeout 再触发看门狗。
    await Future<void>.delayed(const Duration(milliseconds: 5));
    timers[0].fire();
    await _flushAsync();
    expect(idleHits, 1);
    // 静默刷新是维护性重建，不该在弹幕流里报一条"与服务器断开连接"。
    expect(notices, 0);
    // 重连预算被清零后重新计数（不是一次次累加到"重连超过最大次数"）。
    expect(socket.reconnectTime, 1);

    timers[1].fire();
    await _flushAsync();
    expect(calls, 2);
    expect(socket.status, SocketStatus.connected);
    socket.close();
  });

  test('收到下行数据会顺延静默看门狗，不误判超时', () async {
    final connection = _FakeConnection();
    final timers = <_FakeTimer>[];
    var calls = 0;
    final socket = WebScoketUtils(
      url: 'wss://primary.test/ws',
      heartBeatTime: 0,
      rxIdleTimeout: const Duration(days: 1),
      connector: (_, __) {
        calls += 1;
        return connection;
      },
      retryTimerFactory: (_, callback) {
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
    );

    await socket.connect();
    final before = timers.length;
    expect(before, greaterThan(0));
    timers.last.fire();
    await _flushAsync();
    // 未超时：只是重新排期，不能重连。
    expect(timers.length, before + 1);
    expect(timers.last.isActive, isTrue);
    expect(calls, 1);
    expect(socket.status, SocketStatus.connected);
    socket.close();
  });
}
