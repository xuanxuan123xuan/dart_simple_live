import 'dart:math' as math;
import 'dart:ui';

import 'package:screen_retriever/screen_retriever.dart';

Rect displayWorkArea(Display display) =>
    (display.visiblePosition ?? Offset.zero) &
    (display.visibleSize ?? display.size);

Rect windowPlacementArea(Display display, {required bool isLinux}) {
  final area = displayWorkArea(display);
  if (!isLinux) return area;

  // GTK sizes the client area, while macOS reports the entire window frame.
  // Leave room for the theme's header bar and borders on small desktops.
  return Rect.fromLTWH(
    area.left,
    area.top,
    math.max(280, area.width - 16),
    math.max(280, area.height - 64),
  );
}

Rect centeredWindowBounds(Rect area, Size nativeSize) {
  final width = math.min(area.width, nativeSize.width);
  final height = math.min(area.height, nativeSize.height);
  return Rect.fromLTWH(
    area.left + ((area.width - width) / 2).floor(),
    area.top + ((area.height - height) / 2).floor(),
    width,
    height,
  );
}
