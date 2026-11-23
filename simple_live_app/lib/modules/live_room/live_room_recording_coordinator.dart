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
  }) : _service = service ?? RecordingService.instance;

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
  bool _disposed = false;
  bool _choosing = false;

  bool get active =>
      _sessionId != null && _service.activeSession?.id == _sessionId;
  bool get busy => _choosing || _togglePending != null;
  bool get requested => active || _togglePending != null;
  bool get waitingToResume => false;
  bool get mutationInProgress => busy;
  RecordingService get service => _service;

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
    final factory = sourceFactory;
    if (factory == null) {
      final error = StateError('Recording source is not connected');
      RecordingDiagnostics.instance.write('ui.start.blocked',
          data: {'reason': error.toString()});
      showMessage('当前播放器尚未提供录制接口');
      return;
    }
    _choosing = true;
    notifyListeners();
    try {
      final mode = await chooseRecordingMode(context);
      if (mode == null || _disposed || !canRecord()) return;
      final directory = await resolveOrChooseRecordingDirectory();
      if (directory == null || _disposed || !canRecord()) return;
      await _service.initialize(directory.path);
      await rememberRecordingDirectory(directory);
      final source = await factory(mode, (error, stack) {
        RecordingDiagnostics.instance.write('ui.source.error',
            error: error, stackTrace: stack);
        if (active) {
          unawaited(stop(reason: '录制写入中断'));
        }
      });
      _source = source;
      await _service.start(RecordingStartRequest(
        roomId: roomId(),
        roomTitle: roomTitle(),
        platform: platform(),
        mode: mode,
        source: source,
      ));
      _sessionId = _service.activeSession?.id;
      if (!_disposed) showMessage('录制已开始');
    } catch (error, stack) {
      RecordingDiagnostics.instance.write('ui.start.failed',
          error: error, stackTrace: stack);
      if (!_disposed) showMessage('无法开始录制：$error');
      _source = null;
      _sessionId = null;
    } finally {
      _choosing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> stop({String reason = '手动停止'}) async {
    if (_disposed && !active) return;
    try {
      await _service.stop(reason: reason);
      if (!_disposed) showMessage('录制已保存，可在“录制文件”中查看');
    } catch (error, stack) {
      RecordingDiagnostics.instance.write('ui.stop.failed',
          error: error, stackTrace: stack);
      if (!_disposed) showMessage('停止录制失败：$error');
      rethrow;
    } finally {
      _sessionId = null;
      _source = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    try {
      if (active || _service.ownsSource(_source ?? _NoopSource.instance)) {
        await _service.stop(reason: '离开直播间');
      }
    } finally {
      _sessionId = null;
      _source = null;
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
