import 'dart:async';
import 'package:flutter/services.dart';
import 'recording_native_command_runner.dart';
import 'recording_models.dart';

typedef OhosMpvRecordingState = RecordingLifecycleState;

class OhosMpvRecordingBridge {
  OhosMpvRecordingBridge({
    required int generation,
    RecordingNativeCommandRunner? commands,
    Stream<dynamic>? events,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _generation = generation,
       _commands = commands ?? MethodChannelRecordingNativeCommandRunner(),
       _events = events ?? const EventChannel('simple_live/ohos_mpv_events').receiveBroadcastStream(),
       _onError = onError;
  final int _generation;
  final RecordingNativeCommandRunner _commands;
  final Stream<dynamic> _events;
  final void Function(Object error, StackTrace stackTrace)? _onError;
  StreamSubscription<dynamic>? _eventSubscription;
  Future<void>? _stopFuture;
  OhosMpvRecordingState _state = OhosMpvRecordingState.idle;
  String? _path;
  RecordingError? _lastError;
  OhosMpvRecordingException? _lastNativeError;
  bool _initialized = false;
  int get generation => _generation;
  String? get path => _path;
  OhosMpvRecordingState get state => _state;
  RecordingError? get lastError => _lastError;
  OhosMpvRecordingException? get lastNativeError => _lastNativeError;
  bool get isRecording => {
        OhosMpvRecordingState.starting,
        OhosMpvRecordingState.recording,
        OhosMpvRecordingState.stopping,
        OhosMpvRecordingState.failed,
      }.contains(_state);

  Future<void> initialize() async {
    if (_state == OhosMpvRecordingState.released) throw StateError('录制桥已经释放');
    if (_initialized) return;
    _eventSubscription = _events.listen(_handleEvent, onError: (Object error, StackTrace stack) => _report(error, stack));
    try {
      await _commands.initialize(generation: _generation);
      _initialized = true;
    } on Object catch (error, stack) {
      await _eventSubscription?.cancel();
      _eventSubscription = null;
      _report(error, stack);
      rethrow;
    }
  }

  Future<void> start(String outputPath) async {
    await initialize();
    if (outputPath.trim().isEmpty) throw ArgumentError.value(outputPath, 'outputPath', '录制路径不能为空');
    if (_state != OhosMpvRecordingState.idle) throw StateError('录制已经开始或正在停止');
    _state = OhosMpvRecordingState.starting;
    _path = outputPath;
    _lastError = null;
    _lastNativeError = null;
    try {
      await _commands.start(generation: _generation, path: outputPath);
      final recordingError = _lastNativeError;
      if (recordingError != null) throw recordingError;
      _state = OhosMpvRecordingState.recording;
    } on Object catch (error, stack) {
      _lastNativeError = error is OhosMpvRecordingException
          ? error
          : OhosMpvRecordingException.from(error);
      _lastError = _toRecordingError(error);
      _state = OhosMpvRecordingState.failed;
      _report(error, stack);
      rethrow;
    }
  }

  Future<void> stop() {
    final pending = _stopFuture;
    if (pending != null) return pending;
    if (!isRecording) return Future<void>.value();
    final operation = _stop();
    _stopFuture = operation;
    return operation.whenComplete(() => _stopFuture = null);
  }

  Future<void> _stop() async {
    _state = OhosMpvRecordingState.stopping;
    try {
      await _commands.stop(generation: _generation);
      var stopped = false;
      for (var attempt = 0; attempt < 20; attempt++) {
        final snapshot = await _commands.poll(generation: _generation);
        if (snapshot['generation'] == _generation &&
            snapshot['active'] == false) {
          final nativeError = snapshot['nativeError'];
          if (_lastNativeError == null && nativeError is int && nativeError > 0) {
            _lastNativeError = OhosMpvRecordingException(
              'native_recording_failed',
              nativeError == 1
                  ? '当前 libmpv 无法打开 MKV 封装器'
                  : 'libmpv 报告录制写入或收尾失败',
              nativeCode: nativeError,
            );
            _lastError = _toRecordingError(_lastNativeError!);
          }
          stopped = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (!stopped) {
        throw const OhosMpvRecordingException(
          'native_recording_not_stopped',
          'Native MPV 尚未确认录制已停止',
        );
      }
      _state = OhosMpvRecordingState.idle;
      _path = null;
    } on Object catch (error, stack) {
      _lastNativeError = error is OhosMpvRecordingException
          ? error
          : OhosMpvRecordingException.from(error);
      _lastError = _toRecordingError(error);
      _state = OhosMpvRecordingState.failed;
      _report(error, stack);
      rethrow;
    }
  }

  Future<void> release() async {
    if (_state == OhosMpvRecordingState.released) return;
    Object? releaseError;
    StackTrace? releaseStack;
    try {
      await stop();
    } on Object {
      // Release still has to run so the native bridge can be detached.
    }
    try {
      await _commands.release(generation: _generation);
    } on Object catch (error, stack) {
      releaseError = error;
      releaseStack = stack;
      _lastNativeError = error is OhosMpvRecordingException
          ? error
          : OhosMpvRecordingException.from(error);
      _lastError = _toRecordingError(error);
      _state = OhosMpvRecordingState.failed;
      _report(error, stack);
    }
    if (releaseError == null) {
      await _eventSubscription?.cancel();
      _eventSubscription = null;
      _state = OhosMpvRecordingState.released;
    }
    if (releaseError != null) {
      Error.throwWithStackTrace(releaseError!, releaseStack!);
    }
    // A successful native release closes the bridge even when the preceding
    // stop command reported an error. The owning service has already recorded
    // that stop error and must be allowed to drop the source handle.
  }

  Future<Map<String, dynamic>> poll() async {
    await initialize();
    return _commands.poll(generation: _generation);
  }
  Future<RecordingCapabilities> recordingCapabilities() async {
    await initialize();
    return RecordingCapabilities.fromNative(
      await _commands.capabilities(generation: _generation),
    );
  }

  Future<Map<String, dynamic>> capabilities() =>
      _commands.capabilities(generation: _generation);

  void _handleEvent(dynamic event) {
    if (event is! Map) return;
    final generation = event['gen'];
    if (generation is! int || generation != _generation) return;
    final kind = event['kind'];
    final name = event['name'];
    if (kind == 'recording' &&
        (name == 'recording-error' || name == 'nativeRecordingError')) {
      final category = event['category']?.toString();
      final nativeCode = event['code'];
      final text = event['text']?.toString().trim();
      final details = <String>[
        if (category != null && category.isNotEmpty) category,
        if (nativeCode is int) 'code=$nativeCode',
        if (text != null && text.isNotEmpty) text,
      ];
      final nativeError = OhosMpvRecordingException(
        'native_recording_failed',
        details.isEmpty ? 'native recording failed' : details.join(': '),
        nativeCode: nativeCode is num ? nativeCode.toInt() : null,
      );
      _lastNativeError ??= nativeError;
      _lastError = _toRecordingError(_lastNativeError!);
      if (_state != OhosMpvRecordingState.released &&
          _state != OhosMpvRecordingState.stopping) {
        _state = OhosMpvRecordingState.failed;
      }
      _report(nativeError, StackTrace.current);
    }
  }
  RecordingError _toRecordingError(Object error) {
    if (error is OhosMpvRecordingException) {
      return RecordingError(
        code: error.code == 'recording_unavailable'
            ? RecordingErrorCode.unsupported
            : RecordingErrorCode.native,
        message: error.message,
        nativeCode: error.nativeCode,
        nativeErrorCode: error.code,
        cause: error.toString(),
        occurredAt: DateTime.now(),
      );
    }
    return RecordingError(
      code: RecordingErrorCode.native,
      message: error.toString(),
      occurredAt: DateTime.now(),
    );
  }
  void _report(Object error, StackTrace stack) {
    _onError?.call(error is PlatformException ? OhosMpvRecordingException.from(error) : error, stack);
  }
}

class OhosMpvRecordingSource
    implements RecordingSource, RecordingSourceLifetime {
  OhosMpvRecordingSource({
    required this.bridge,
    this.readMediaPosition,
  });

  final OhosMpvRecordingBridge bridge;
  final Future<String?> Function()? readMediaPosition;

  @override
  Future<void> start(String path) => bridge.start(path);

  @override
  Future<void> stop() async {
    await bridge.stop();
    final nativeError = bridge.lastNativeError;
    if (nativeError != null) throw nativeError;
  }

  @override
  Future<Duration> mediaPosition() async {
    final value = await readMediaPosition?.call();
    final seconds = double.tryParse(value?.trim() ?? '');
    if (seconds == null || !seconds.isFinite || seconds < 0) {
      return Duration.zero;
    }
    return Duration(milliseconds: (seconds * 1000).round());
  }

  @override
  Future<RecordingTimeline?> timeline() async => null;

  @override
  Future<void> release() => bridge.release();
}
