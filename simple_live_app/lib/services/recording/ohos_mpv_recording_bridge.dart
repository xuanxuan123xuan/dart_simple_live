import 'dart:async';
import 'package:flutter/services.dart';
import 'recording_native_command_runner.dart';
import 'recording_models.dart';

enum OhosMpvRecordingState { idle, starting, recording, stopping, failed, released }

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
  bool _initialized = false;
  int get generation => _generation;
  String? get path => _path;
  OhosMpvRecordingState get state => _state;
  bool get isRecording => _state == OhosMpvRecordingState.starting || _state == OhosMpvRecordingState.recording || _state == OhosMpvRecordingState.stopping;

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
    try {
      await _commands.start(generation: _generation, path: outputPath);
      _state = OhosMpvRecordingState.recording;
    } on Object catch (error, stack) {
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
      _state = OhosMpvRecordingState.idle;
    } on Object catch (error, stack) {
      _state = OhosMpvRecordingState.failed;
      _report(error, stack);
      rethrow;
    }
  }

  Future<void> release() async {
    if (_state == OhosMpvRecordingState.released) return;
    try {
      await stop();
      await _commands.release(generation: _generation);
    } finally {
      await _eventSubscription?.cancel();
      _eventSubscription = null;
      _state = OhosMpvRecordingState.released;
    }
  }

  Future<Map<String, dynamic>> poll() async {
    await initialize();
    return _commands.poll(generation: _generation);
  }
  Future<RecordingCapabilities> recordingCapabilities() async =>
      RecordingCapabilities.fromNative(
        await _commands.capabilities(generation: _generation),
      );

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
      _report(
        OhosMpvRecordingException(
          'native_recording_failed',
          details.isEmpty ? 'native recording failed' : details.join(': '),
        ),
        StackTrace.current,
      );
      if (_state != OhosMpvRecordingState.released) _state = OhosMpvRecordingState.failed;
    }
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
  Future<void> stop() => bridge.stop();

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
