import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/services/ohos_display_service.dart';

/// Settings can be edited on the cover screen. Starting playback still
/// requires enough space in the current window.
class MultiRoomSettingsVisibility extends StatefulWidget {
  const MultiRoomSettingsVisibility({super.key, required this.builder});

  final Widget Function(BuildContext, bool visible) builder;

  @override
  State<MultiRoomSettingsVisibility> createState() =>
      _MultiRoomSettingsVisibilityState();
}

class _MultiRoomSettingsVisibilityState
    extends State<MultiRoomSettingsVisibility> {
  // 折叠模式列表包含内外屏，每次打开页面只需查询一次。
  late final _largestSide = OhosDisplayService.instance.getFoldableShortSide();

  @override
  Widget build(BuildContext context) {
    final fits = PlatformUtils.supportsInlineMultiRoomOf(context);
    if (defaultTargetPlatform != TargetPlatform.ohos) {
      return widget.builder(context, fits);
    }
    return FutureBuilder<double?>(
      future: _largestSide,
      builder: (context, snapshot) {
        // 外屏冷启动或折叠时，等内屏尺寸返回后再决定是否退出设置页。
        if (!fits && snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final largePanel =
            PlatformUtils.supportsMultiRoomSize(snapshot.data ?? 0);
        return widget.builder(context, fits || largePanel);
      },
    );
  }
}
