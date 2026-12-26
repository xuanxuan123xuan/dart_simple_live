import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class OhosDisplayService {
  OhosDisplayService({
    MethodChannel? channel,
    bool Function()? isOhos,
  })  : _channel = channel ?? const MethodChannel('simple_live/ohos_display'),
        _isOhos =
            isOhos ?? (() => defaultTargetPlatform == TargetPlatform.ohos);

  static final OhosDisplayService instance = OhosDisplayService();

  final MethodChannel _channel;
  final bool Function() _isOhos;
  bool? _keepScreenOn;

  /// 最大内置折叠屏的逻辑短边。普通设备和查询失败时按当前窗口判断。
  Future<double?> getFoldableShortSide() async {
    if (!_isOhos()) return null;
    try {
      final side = await _channel.invokeMethod<num>('getFoldableShortSide');
      return side?.toDouble();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    if (!_isOhos() || _keepScreenOn == enabled) {
      return;
    }
    try {
      await _channel.invokeMethod<void>(
        'setKeepScreenOn',
        <String, bool>{'enabled': enabled},
      );
      _keepScreenOn = enabled;
    } catch (_) {
      // A detached/recreated ability invalidates the cached window state.
      _keepScreenOn = null;
      rethrow;
    }
  }

  Future<bool> getKeepScreenOn() async {
    if (!_isOhos()) {
      return false;
    }
    final enabled = await _channel.invokeMethod<bool>('getKeepScreenOn');
    _keepScreenOn = enabled ?? false;
    return _keepScreenOn!;
  }
}
