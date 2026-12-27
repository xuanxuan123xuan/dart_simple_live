import 'dart:async';

import 'package:flutter/services.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';

/// Controls one native popover at a time and ignores events from old sessions.
class NativePlayerVolume {
  static const _channel = MethodChannel('simple_live/native_volume');
  static int _generation = 0;
  static void Function(double)? _onChanged;
  static VoidCallback? _onDismissed;
  static VoidCallback? _onMute;
  static Object? _owner;
  static String? _tabs;

  // The fullscreen toolbar can be native even when page content uses Flutter.
  static bool get available =>
      IosNativeTabs.isReady && IosNativeTabs.session.value != null;

  static void _sessionChanged() {
    if (_tabs != IosNativeTabs.session.value) unawaited(dismiss());
  }

  static void _finish(String session, {bool notify = true}) {
    if (session != '$_generation') return;
    final callback = _onDismissed;
    _onChanged = null;
    _onMute = null;
    _onDismissed = null;
    _owner = null;
    _tabs = null;
    IosNativeTabs.session.removeListener(_sessionChanged);
    _channel.setMethodCallHandler(null);
    if (notify) callback?.call();
  }

  static Future<bool> show({
    required Rect anchor,
    required double value,
    required void Function(double) onChanged,
    required VoidCallback onDismissed,
    required VoidCallback onMute,
    Object? owner,
    bool keepAlive = false,
  }) async {
    if (!available) return false;
    if (_onDismissed != null) unawaited(dismiss());
    final session = '${++_generation}';
    _owner = owner;
    _tabs = IosNativeTabs.session.value;
    IosNativeTabs.session.addListener(_sessionChanged);
    _onChanged = onChanged;
    _onDismissed = onDismissed;
    _onMute = onMute;
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (args is! Map || args['session'] != '$_generation') return;
      if (call.method == 'changed' && args['value'] is num) {
        _onChanged?.call((args['value'] as num).toDouble());
      } else if (call.method == 'mute') {
        _onMute?.call();
      } else if (call.method == 'dismissed') {
        _finish(session);
      }
    });
    try {
      final shown = await _channel.invokeMethod<bool>('show', {
            'session': session,
            'value': value,
            'keepAlive': keepAlive,
            'anchor': {
              'x': anchor.left,
              'y': anchor.top,
              'width': anchor.width,
              'height': anchor.height
            },
          }).timeout(const Duration(seconds: 3)) ??
          false;
      if (session != '$_generation' || _onDismissed == null) return true;
      if (!shown) _finish(session, notify: false);
      return shown;
    } on TimeoutException {
      if (session == '$_generation') await dismiss();
      return true;
    } on Exception {
      if (session != '$_generation' || _onDismissed == null) return true;
      _finish(session, notify: false);
      return false;
    }
  }

  static Future<void> dismiss({Object? owner}) async {
    if (_onDismissed == null || (owner != null && !identical(owner, _owner))) {
      return;
    }
    final session = '$_generation';
    _finish(session);
    try {
      await _channel.invokeMethod<void>('dismiss', {'session': session});
    } on PlatformException {
      // The Flutter fallback owns no native popover.
    } on MissingPluginException {
      // The bridge is unavailable on this build.
    }
  }
}
