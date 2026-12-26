import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:simple_live_app/app/log.dart';

class BackgroundPlaybackService {
  BackgroundPlaybackService._()
      : _channel = const MethodChannel('simple_live/background_playback'),
        _isSupported = _defaultIsSupported {
    _channel.setMethodCallHandler(_handleNativeControl);
  }

  @visibleForTesting
  BackgroundPlaybackService.test({
    required MethodChannel channel,
    bool supported = true,
  })  : _channel = channel,
        _isSupported = (() => supported) {
    _channel.setMethodCallHandler(_handleNativeControl);
  }

  static final BackgroundPlaybackService instance =
      BackgroundPlaybackService._();

  static bool _defaultIsSupported() => Platform.isAndroid || Platform.isIOS;

  final MethodChannel _channel;
  final bool Function() _isSupported;
  Future<void> Function(String control)? _androidControlHandler;

  bool _running = false;
  Map<String, Object?>? _metadata;
  Future<void> _transition = Future<void>.value();

  Future<void> _handleNativeControl(MethodCall call) async {
    final androidHandler = _androidControlHandler;
    if (androidHandler != null) {
      await androidHandler(call.method);
    }
  }

  /// Registers the callback for Android notification and media controls.
  void setAndroidControlHandler(
    Future<void> Function(String control)? handler,
  ) {
    _androidControlHandler = handler;
  }

  Future<void> start({bool requireAudioSession = false}) async {
    if (!_isSupported()) {
      return;
    }
    return _enqueue(() async {
      // Another player can release the shared iOS audio session while the
      // background service is still running. PiP needs a fresh activation.
      if (_running && !requireAudioSession) return;
      await _channel.invokeMethod('start');
      if (_running) return;
      _running = true;
      final metadata = _metadata;
      if (metadata != null) {
        await _channel.invokeMethod('updateMetadata', metadata);
      }
    }, propagateErrors: requireAudioSession);
  }

  Future<void> updateMetadata({
    required String assetId,
    required String siteId,
    required String roomId,
    required String title,
    required String artist,
    required String album,
    String? artwork,
  }) async {
    if (!_isSupported()) return;
    final metadata = <String, Object?>{
      'assetId': assetId,
      'siteId': siteId,
      'roomId': roomId,
      'title': title,
      'artist': artist,
      'album': album,
      if (artwork != null && artwork.trim().isNotEmpty)
        'artwork': artwork.trim(),
    };
    _metadata = metadata;
    if (!_running) return;
    return _enqueue(() async {
      if (!_running) return;
      await _channel.invokeMethod('updateMetadata', metadata);
    });
  }

  Future<void> updatePlaybackState({required bool playing}) async {
    if (!_isSupported()) return;
    return _enqueue(() async {
      await _channel.invokeMethod('setPlaybackState', {'playing': playing});
    });
  }

  Future<void> stop() async {
    if (!_isSupported()) {
      return;
    }
    return _enqueue(() async {
      if (!_running) return;
      await _channel.invokeMethod('stop');
      _running = false;
    });
  }

  Future<void> _enqueue(
    Future<void> Function() operation, {
    bool propagateErrors = false,
  }) {
    final result = _transition.then((_) => operation());
    // PiP needs the actual activation result. Keep the queue usable for
    // retries and preserve best-effort behavior for background controls.
    _transition = result.catchError((Object error) {
      Log.logPrint(error);
    });
    return propagateErrors ? result : _transition;
  }
}
