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
      active ||
      _togglePending != null ||
      (_source != null && !active && _service.ownsSource(_source!)) ||
      {
        RecordingLifecycleState.starting,
        RecordingLifecycleState.recording,
        RecordingLifecycleState.stopping,
      }.contains(_state);
  bool get waitingToResume => false;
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

  Future<void> _start(BuildContext context) async {
    if (_disposed || active || !canRecord()) return;
    final revision = ++_intentRevision;
    final factory = sourceFactory;
    if (factory == null) {
      final error = StateError('Recording source is not connected');
      RecordingDiagnostics.instance.write('ui.start.blocked',
          data: {'reason': error.toString()});
      showMessage('当前播放器尚未提供录制接口');
      _state = RecordingLifecycleState.failed;
      return;
    }
    _state = RecordingLifecycleState.starting;
    _choosing = true;
    notifyListeners();
    try {
      final mode = await chooseRecordingMode(
        context,
        originalOnly: _service.savesOriginalOnly,
      );
      if (mode == null ||
          _disposed ||
          revision != _intentRevision ||
          !canRecord()) {
        return;
      }
      final directory = await resolveOrChooseRecordingDirectory();
      if (directory == null ||
          _disposed ||
          revision != _intentRevision ||
          !canRecord()) {
        return;
      }
      await _service.initialize(directory.path);
      await rememberRecordingDirectory(directory);
      if (_disposed || revision != _intentRevision || !canRecord()) return;
      var sourceFailed = false;
      final source = await factory(mode, (error, stack) {
        sourceFailed = true;
        RecordingDiagnostics.instance.write('ui.source.error',
            error: error, stackTrace: stack);
        if (active) {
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
      _sessionId = _service.activeSession?.id;
      _state = RecordingLifecycleState.recording;
      _lastError = null;
      if (sourceFailed && revision == _intentRevision) {
        await stop(reason: '录制写入中断');
      } else if (!_disposed && revision == _intentRevision) {
        showMessage('正在录制，可在停止后检查 MKV');
      }
    } catch (error, stack) {
      RecordingDiagnostics.instance.write('ui.start.failed',
          error: error, stackTrace: stack);
      if (!_disposed) showMessage('无法开始录制：$error');
      _state = RecordingLifecycleState.failed;
      _lastError = error is RecordingError ? error : RecordingError(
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

  Future<void> stop({String reason = '手动停止'}) {
    ++_intentRevision;
    if (_stopPending != null) return _stopPending!;
    if (_source == null) return Future<void>.value();
    final operation = _stop(reason);
    return _stopPending = operation.whenComplete(() {
      _stopPending = null;
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> _stop(String reason) async {
    _state = RecordingLifecycleState.stopping;
    try {
      await _service.stop(reason: reason);
      final session = _service.sessions.where(
        (session) => session.id == _sessionId,
      ).firstOrNull;
      _lastError = session?.failure;
      _state = _lastError == null
          ? RecordingLifecycleState.idle
          : RecordingLifecycleState.failed;
      if (!_disposed && session != null) {
        showMessage(session.error ?? '录制已保存，可在“录制文件”中查看');
      }
    } catch (error, stack) {
      RecordingDiagnostics.instance.write('ui.stop.failed',
          error: error, stackTrace: stack);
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
    ++_intentRevision;
    _state = RecordingLifecycleState.stopping;
    try {
      if (_source != null) {
        try {
          await stop(reason: '离开直播间');
        } on Object catch (error, stack) {
          RecordingDiagnostics.instance.write('ui.close.stopFailed',
              error: error, stackTrace: stack);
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
