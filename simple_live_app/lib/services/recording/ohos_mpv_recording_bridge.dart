import 'dart:async';

import 'package:flutter/services.dart';

import 'recording_native_command_runner.dart';

enum OhosMpvRecordingState { idle, starting, recording, stopping, failed, released }

/// Owns one native mpv stream-record job for one player generation.
class OhosMpvRecordingBridge {
  OhosMpvRecordingBridge({
    required int generation,
    RecordingNativeCommandRunner? commands,
    Stream<dynamic>? events,
    void Function(Object error, StackTrace stackTrace)? onError,
  })  : _generation = generation,
        _commands = commands ?? MethodChannelRecordingNativeCommandRunner(),
        _events = events ??
            const EventChannel('simple_live/ohos_mpv_events')
                .receiveBroadcastStream(),
        _onError = onError;

  final RecordingNativeCommandRunner _commands;
  final Stream<dynamic> _events;
  final void Function(Object error, StackTrace stackTrace)? _onError;
  final int _generation;
  StreamSubscription<dynamic>? _eventSubscription;
  Future<void>? _stopFuture;
  OhosMpvRecordingState _state = OhosMpvRecordingState.idle;
  String? _path;
  bool _initialized = false;

  int get generation => _generation;
  String? get path => _path;
  OhosMpvRecordingState get state => _state;
  bool get isRecording =>
      _state == OhosMpvRecordingState.starting ||
      _state == OhosMpvRecordingState.recording ||
      _state == OhosMpvRecordingState.stopping;

  Future<void> initialize() async {
    if (_state == OhosMpvRecordingState.released) {
      throw StateError('录制桥已经释放');
    }
    if (_initialized) return;
    _eventSubscription = _events.listen(_handleEvent, onError: (Object error, StackTrace stack) {
      _report(error, stack);
    });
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
    if (outputPath.trim().isEmpty) {
      throw ArgumentError.value(outputPath, 'outputPath', '录制路径不能为空');
    }
    if (_state != OhosMpvRecordingState.idle) {
      throw StateError('录制已经开始或正在停止');
    }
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

  Future<Map<String, dynamic>> capabilities() => _commands.capabilities();

  void _handleEvent(dynamic event) {
    if (event is! Map) return;
    final eventGeneration = event['gen'];
    if (eventGeneration is int && eventGeneration != _generation) return;
    if (event['kind'] == 'recording' && event['name'] == 'recording-error') {
      final code = event['code'];
      _report(
        OhosMpvRecordingException(
          code is int ? 'native_$code' : 'native_recording_failed',
          '${event['text'] ?? 'native recording failed'}',
        ),
        StackTrace.current,
      );
      if (_state != OhosMpvRecordingState.released) {
        _state = OhosMpvRecordingState.failed;
      }
    }
  }

  void _report(Object error, StackTrace stack) {
    _onError?.call(error is PlatformException
        ? OhosMpvRecordingException.from(error)
        : error, stack);
  }
}
