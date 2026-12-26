import 'package:flutter/services.dart';

/// Controls the AVKit session attached to one media_kit video output.
class IosPipSession {
  IosPipSession({
    required this.onControl,
    required this.onStopped,
    this.channel = const MethodChannel('simple_live/ios_pip'),
  });

  final MethodChannel channel;
  final Future<void> Function(String control) onControl;
  final Future<void> Function(bool restoring) onStopped;
  int? _handle;
  bool _requested = false;

  static String failureMessage(PlatformException error) {
    final details = error.details;
    if (details is! Map) return '系统未能启动画中画（错误 $details）';
    final reason = details['reason'] ?? details['underlying'];
    final code = details['code'];
    return reason == null
        ? '系统未能启动画中画（${details['domain']} $code）'
        : '画中画启动失败（$code）\n$reason';
  }

  Future<void> start({
    required int handle,
    required Future<void> Function(bool) setVideoEnabled,
    required Future<void> Function() activateAudio,
    required bool Function() canStart,
  }) async {
    if (_handle != null) return;
    void checkCurrent() {
      if (_handle != handle || !canStart()) throw StateError('Player closed');
    }

    _handle = handle;
    final args = {'handle': handle};
    try {
      checkCurrent();
      final needsSwitch = await channel.invokeMethod<bool>('check', args);
      if (needsSwitch == null) throw UnsupportedError('PiP unavailable');
      checkCurrent();
      // Fail before interrupting the video track if iOS rejects playback.
      await activateAudio();
      checkCurrent();
      if (needsSwitch) {
        // Detach libmpv's video output before replacing its render context.
        // Audio and the original live connection stay on the same player.
        try {
          await setVideoEnabled(false);
          checkCurrent();
          if (await channel.invokeMethod<bool>('prepare', args) != true) {
            throw StateError('Could not switch video output');
          }
        } finally {
          await setVideoEnabled(true);
        }
      }
      checkCurrent();
      channel.setMethodCallHandler(_receive);
      _requested = true;
      Future<void> startNative() async {
        if (await channel.invokeMethod<bool>('start', args) != true) {
          throw StateError('PiP failed to start');
        }
      }

      try {
        await startNative();
      } on PlatformException catch (error) {
        // AVKit has already torn down the rejected source. Retry once with
        // a fresh controller, keeping the live connection and renderer.
        if (error.code != 'pip_start_failed' ||
            error.details is! Map ||
            error.details['domain'] != 'AVKitErrorDomain' ||
            error.details['code'] != -1001) {
          rethrow;
        }
        checkCurrent();
        await activateAudio();
        checkCurrent();
        await startNative();
      }
    } catch (_) {
      if (_handle == handle) _detach();
      rethrow;
    }
  }

  Future<void> _receive(MethodCall call) async {
    final args = call.arguments as Map;
    if (_handle == null || args['handle'] != _handle) return;
    switch (call.method) {
      case 'pause':
      case 'play':
        await onControl(call.method);
        break;
      case 'stopped':
        _detach();
        await onStopped(args['restoring'] == true);
        break;
    }
  }

  Future<void> updatePlaying(bool playing) async {
    if (!_requested) return;
    await channel.invokeMethod<void>('playing', {
      'handle': _handle,
      'playing': playing,
    });
  }

  Future<void> stop() async {
    final handle = _handle;
    final requested = _requested;
    _detach();
    if (requested) await channel.invokeMethod<void>('stop', {'handle': handle});
  }

  void _detach() {
    if (_requested) channel.setMethodCallHandler(null);
    _requested = false;
    _handle = null;
  }
}
