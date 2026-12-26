import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class PlatformUtils {
  static const int mobileMultiRoomMax = 4;

  PlatformUtils._();

  static bool get isOhos => Platform.operatingSystem == 'ohos';

  static bool get isMobileApp => Platform.isAndroid || Platform.isIOS || isOhos;

  static bool get isDesktop =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  static bool get supportsAdvancedSettings =>
      defaultTargetPlatform != TargetPlatform.ohos;

  static bool get supportsHoldPreview =>
      defaultTargetPlatform != TargetPlatform.iOS ||
      const bool.fromEnvironment('SL_ENABLE_IOS_HOLD_PREVIEW',
          defaultValue: true);

  static bool get supportsPlayerGestures =>
      defaultTargetPlatform == TargetPlatform.ohos ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux;

  /// 多开同屏所需的最小屏幕短边（逻辑像素）。
  ///
  /// 与 `live_room_page.dart` 判定 `isCompactMobile` 的阈值保持一致：短边 ≥ 600
  /// 时直播间才启用横向分栏布局，也只有这种尺寸才放得下并排的多个播放器。
  static const double multiRoomMinShortestSide = 600;

  static bool supportsMultiRoomSize(double shortestSide) =>
      shortestSide >= multiRoomMinShortestSide;

  /// 仅限制移动端同屏网格，直播间内的长按预览不受窗口大小限制。
  static String? get inlineMultiRoomUnavailableReason {
    if (isMobileApp && !supportsMultiRoomSize(_shortestSide)) {
      return "屏幕太小，多开同屏需要平板或桌面端";
    }
    return null;
  }

  /// 当前设备是否支持在同一窗口内多开同屏。
  ///
  /// 手机按屏幕短边判定，平板（iPad / 安卓平板）与桌面端均可多开；
  /// 在 widget 的 build 里请优先用 [supportsInlineMultiRoomOf]，它会随窗口尺寸变化重建。
  static bool get supportsInlineMultiRoom =>
      inlineMultiRoomUnavailableReason == null;

  /// [supportsInlineMultiRoom] 的响应式版本。
  ///
  /// 通过 `MediaQuery` 读取尺寸，分屏 / 悬浮窗改变窗口大小时会触发重建。
  static bool supportsInlineMultiRoomOf(BuildContext context) {
    if (isDesktop) {
      return true;
    }
    return supportsMultiRoomSize(MediaQuery.sizeOf(context).shortestSide);
  }

  /// 当前窗口的逻辑短边。取不到时返回 0（按不支持处理）。
  static double get _shortestSide {
    final view = ui.PlatformDispatcher.instance.implicitView;
    if (view == null) {
      return 0;
    }
    final ratio = view.devicePixelRatio;
    if (ratio <= 0) {
      return 0;
    }
    return (view.physicalSize / ratio).shortestSide;
  }
}
