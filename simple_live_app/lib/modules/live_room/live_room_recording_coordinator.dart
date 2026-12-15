import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:simple_live_app/modules/recordings/recording_preferences.dart';
import 'package:simple_live_app/services/recording/recording_diagnostics.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:simple_live_app/services/recording/recording_service.dart';

/// Creates a recorder that owns the already-open player source.
///
/// The coordinator deliberately accepts the source through an interface. The
/// HarmonyOS MPV adapter can be supplied later without coupling this binding
/// to [live_room_controller.dart] or to a particular native player package.
typedef RecordingSourceFactory = FutureOr<RecordingSource> Function(
    RecordingMode mode, void Function(Object error, StackTrace stack));

/// Room-independent recording binding used by the More menu.
///
/// This class owns only the recording intent and service lifecycle. A room
/// controller can construct it when it is ready to provide a
/// [RecordingSourceFactory].
class LiveRoomRecordingCoordinator extends ChangeNotifier {
  LiveRoomRecordingCoordinator({
    required this.roomId,
    required this.roomTitle,
    required this.platform,
    required this.canRecord,
    this.player,
    this.danmakuVisible,
    this.sourceFactory,
    this.prepareRecording,
    RecordingService? service,
    this.showMessage = SmartDialog.showToast,
  }) : _service = service ?? RecordingService.instance {
    _service.addListener(_serviceChanged);
  }

  final String Function() roomId;
  final String Function() roomTitle;
  final String Function() platform;
  final bool Function() canRecord;

  /// Kept as an optional opaque callback for source-compatible room wiring.
  /// The coordinator never calls it directly.
  final Object Function()? player;
  final bool Function()? danmakuVisible;
  final RecordingSourceFactory? sourceFactory;
  final Future<RecordingMode?> Function(BuildContext)? prepareRecording;
  final void Function(String message) showMessage;
  final RecordingService _service;

  String? _sessionId;
  RecordingSource? _source;
  Future<void>? _togglePending;
  Future<void>? _stopPending;
  bool _disposed = false;
  bool _choosing = false;
  int _intentRevision = 0;
  RecordingLifecycleState _state = RecordingLifecycleState.idle;
  RecordingError? _lastError;

  bool get active =>
      _sessionId != null && _service.activeSession?.id == _sessionId;
  bool get busy =>
      _choosing ||
      _togglePending != null ||
      _stopPending != null ||
      (_source != null && !active && _service.ownsSource(_source!)) ||
      {
        RecordingLifecycleState.starting,
        RecordingLifecycleState.stopping,
      }.contains(_state);
  bool get requested =>
      waitingToResume ||
      active ||
      _togglePending != null ||
      (_source != null && !active && _service.ownsSource(_source!)) ||
      {
        RecordingLifecycleState.starting,
        RecordingLifecycleState.recording,
        RecordingLifecycleState.stopping,
      }.contains(_state);
  bool _continueOnSwitch = false;
  RecordingSession? _previousSegment;
  Timer? _resumeTimeout;
  int? _resumeGeneration;
  bool _firstFrame = false;
  bool _supported = false;

  bool get waitingToResume => _previousSegment != null;
  bool get continueOnSwitch => _continueOnSwitch;

  void setContinueOnSwitch(bool enabled) {
    if (_disposed || (enabled && busy)) return;
    _continueOnSwitch = enabled;
    if (!enabled) _clearResume();
    notifyListeners();
  }

  void _clearResume() {
    _resumeTimeout?.cancel();
    _resumeTimeout = null;
    _previousSegment = null;
    _resumeGeneration = null;
    _firstFrame = false;
    _supported = false;
  }

  void cancelResume([String? message]) {
    if (_disposed || !waitingToResume) return;
    _clearResume();
    if (message != null) showMessage(message);
    notifyListeners();
  }

  void sourceAssigned(int generation) {
    if (!waitingToResume) return;
    _resumeGeneration = generation;
    _firstFrame = false;
    _supported = false;
  }

  void capabilitiesChanged() {
    if (!_disposed) notifyListeners();
  }

  Future<void> sourceReady(int generation,
      {bool firstFrame = false, bool? supported}) async {
    final previous = _previousSegment;
    if (_disposed || previous == null || generation != _resumeGeneration)
      return;
    if (supported == false) {
      cancelResume('当前线路不支持录制，已取消续录');
      return;
    }
    _firstFrame |= firstFrame;
    _supported |= supported == true;
    if (!_firstFrame || !_supported) return;
    if (!canRecord() ||
        previous.roomId != roomId() ||
        previous.platform != platform() ||
        _service.isRecording ||
        busy) {
      cancelResume('播放状态已变化，已取消续录');
      return;
    }
    _clearResume();
    await _start(null, resumeMode: previous.mode);
  }

  bool get mutationInProgress => busy;
  RecordingService get service => _service;
  RecordingLifecycleState get state => _state;
  RecordingError? get lastError => _lastError;

  void _serviceChanged() {
    if (_disposed) return;
    if (active) {
      _state = RecordingLifecycleState.recording;
    } else if (_togglePending == null &&
        _state != RecordingLifecycleState.failed) {
      _state = RecordingLifecycleState.idle;
    }
    if (active) _lastError = _service.activeSession?.failure;
    notifyListeners();
  }

  /// Starts or stops the current recording intent.
  Future<void> toggle(BuildContext context) {
    if (_togglePending != null) return _togglePending!;
    final operation = requested ? stop() : _start(context);
    _togglePending = operation.whenComplete(() {
      _togglePending = null;
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
    return _togglePending!;
  }

  Future<RecordingMode?> _prepare(BuildContext context, int revision) async {
    if (prepareRecording != null) return prepareRecording!(context);
    final mode = await chooseRecordingMode(context);
    if (mode == null ||
        _disposed ||
        revision != _intentRevision ||
        !canRecord()) {
      return null;
    }
    final directory = await resolveOrChooseRecordingDirectory();
    if (directory == null ||
        _disposed ||
        revision != _intentRevision ||
        !canRecord()) {
      return null;
    }
    await _service.initialize(directory.path);
    await rememberRecordingDirectory(directory);
    return mode;
  }

  Future<void> _start(BuildContext? context,
      {RecordingMode? resumeMode}) async {
    if (_disposed || active || !canRecord()) return;
    final revision = ++_intentRevision;
    final factory = sourceFactory;
    if (factory == null) {
      final error = StateError('Recording source is not connected');
      RecordingDiagnostics.instance
          .write('ui.start.blocked', data: {'reason': error.toString()});
      showMessage('当前播放器尚未提供录制接口');
      _state = RecordingLifecycleState.failed;
      return;
    }
    _state = RecordingLifecycleState.starting;
    _choosing = true;
    notifyListeners();
    try {
      final mode = resumeMode ?? await _prepare(context!, revision);
      if (mode == null ||
          _disposed ||
          revision != _intentRevision ||
          !canRecord()) {
        return;
      }
      final source = await factory(mode, (error, stack) {
        RecordingDiagnostics.instance
            .write('ui.source.error', error: error, stackTrace: stack);
        if (active && revision == _intentRevision) {
          unawaited(stop(reason: '录制写入中断').catchError((Object _) {}));
        }
      });
      if (_disposed || revision != _intentRevision || !canRecord()) {
        // RecordingSource and RecordingSourceLifetime are both interface
        // classes, so an 'is' check does not promote the local variable.
        if (source is RecordingSourceLifetime) {
          await (source as RecordingSourceLifetime).release();
        }
        return;
      }
      _source = source;
      await _service.start(RecordingStartRequest(
        roomId: roomId(),
        roomTitle: roomTitle(),
        platform: platform(),
        mode: mode,
        source: source,
      ));
      if (_disposed || revision != _intentRevision || !canRecord()) {
        if (_service.ownsSource(source) && _stopPending == null) {
          await _service.stop(reason: '录制请求已取消');
        }
        return;
      }
      _sessionId = _service.activeSession?.id;
      _state = RecordingLifecycleState.recording;
      _lastError = null;
      if (!_disposed) showMessage(resumeMode == null ? '录制已开始' : '已开始录制新分段');
    } catch (error, stack) {
      RecordingDiagnostics.instance
          .write('ui.start.failed', error: error, stackTrace: stack);
      if (!_disposed) showMessage('无法开始录制：$error');
      _state = RecordingLifecycleState.failed;
      _lastError = error is RecordingError
          ? error
          : RecordingError(
              code: RecordingErrorCode.native,
              message: error.toString(),
              occurredAt: DateTime.now(),
            );
      if (_source == null || !_service.ownsSource(_source!)) {
        _source = null;
      }
      _sessionId = null;
    } finally {
      _choosing = false;
      if (!_disposed && _state == RecordingLifecycleState.starting) {
        _state = RecordingLifecycleState.idle;
      }
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> stopForSourceChange(String reason) {
    if (_stopPending != null) return _stopPending!;
    // A single switch can pass through the line, reconnect and load hooks.
    if (waitingToResume) {
      _resumeGeneration = null;
      return Future<void>.value();
    }
    return _requestStop(reason, resume: _continueOnSwitch && active);
  }

  Future<void> stop({String reason = '手动停止'}) {
    cancelResume();
    return _requestStop(reason);
  }

  Future<void> _requestStop(String reason, {bool resume = false}) {
    if (_disposed && !active) return Future<void>.value();
    final revision = ++_intentRevision;
    if (_stopPending != null) return _stopPending!;
    // Nothing has been started through this coordinator, so the service owns
    // no session for this room. Internal callers (line switch, reconnect,
    // lifecycle, player teardown) reach this path on every room entry; silently
    // returning is what keeps them from claiming a file was saved.
    if (_source == null ||
        (!active && !_choosing && !_service.ownsSource(_source!))) {
      return Future<void>.value();
    }
    final operation = _stop(reason, resume ? revision : null);
    return _stopPending = operation.whenComplete(() {
      _stopPending = null;
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> _stop(String reason, int? resumeRevision) async {
    final session = _service.activeSession;
    _state = RecordingLifecycleState.stopping;
    try {
      await _service.stop(reason: reason);
      _lastError = session?.failure;
      _state = session?.status == RecordingStatus.failed
          ? RecordingLifecycleState.failed
          : RecordingLifecycleState.idle;
      if (!_disposed && session != null) {
        final saved = session.failure == null &&
            session.status != RecordingStatus.failed &&
            session.outputPath != null;
        if (saved &&
            resumeRevision == _intentRevision &&
            session.status == RecordingStatus.complete &&
            session.outputPath!.isNotEmpty &&
            !session.captureFailed &&
            session.roomId == roomId() &&
            session.platform == platform()) {
          _previousSegment = session;
          _resumeTimeout = Timer(
              const Duration(seconds: 30), () => cancelResume('等待新线路超时，已取消续录'));
          showMessage('本段已保存，等待新线路出画后续录');
        } else {
          showMessage(saved
              ? '录制已保存，可在“录制文件”中查看'
              : (session.error ??
                  session.failure?.message ??
                  '录制未能保存，可在“录制文件”中查看状态'));
        }
      }
    } catch (error, stack) {
      RecordingDiagnostics.instance
          .write('ui.stop.failed', error: error, stackTrace: stack);
      if (!_disposed) showMessage('停止录制失败：$error');
      _state = RecordingLifecycleState.failed;
      _lastError = RecordingError(
        code: RecordingErrorCode.native,
        message: error.toString(),
        occurredAt: DateTime.now(),
      );
      rethrow;
    } finally {
      _sessionId = null;
      if (_source == null || !_service.ownsSource(_source!)) {
        _source = null;
      }
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    _clearResume();
    ++_intentRevision;
    _state = RecordingLifecycleState.stopping;
    try {
      if (active || _service.ownsSource(_source ?? _NoopSource.instance)) {
        try {
          await _service.stop(reason: '离开直播间');
        } on Object catch (error, stack) {
          RecordingDiagnostics.instance
              .write('ui.close.stopFailed', error: error, stackTrace: stack);
          _state = RecordingLifecycleState.failed;
        }
      }
    } finally {
      _service.removeListener(_serviceChanged);
      _sessionId = null;
      _source = null;
      if (_state != RecordingLifecycleState.failed) {
        _state = RecordingLifecycleState.released;
      }
      super.dispose();
    }
  }
}

/// A sentinel used only to avoid nullable source branching while closing.
class _NoopSource implements RecordingSource {
  const _NoopSource._();
  static const instance = _NoopSource._();
  @override
  Future<void> start(String path) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<Duration> mediaPosition() async => Duration.zero;
  @override
  Future<RecordingTimeline?> timeline() async => null;
}
