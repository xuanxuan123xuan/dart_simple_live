import 'dart:math' as math;
import 'dart:ui';

import 'package:screen_retriever/screen_retriever.dart';

const desktopMinWindowSide = 280.0;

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

/// Windows 的两套插件分别以窗口、显示器自己的 DPI 换算逻辑坐标。
/// 将它们还原到同一个物理坐标系再比较。macOS 始终使用屏幕点。
Display? displayForWindow(
  List<Display> displays,
  Rect window, {
  double? windowsPixelRatio,
}) {
  final frame = scaleWindowRect(window, windowsPixelRatio ?? 1);
  Display? best;
  var bestArea = 0.0;
  for (final display in displays) {
    final scale = windowsPixelRatio == null
        ? 1.0
        : display.scaleFactor?.toDouble() ?? 1.0;
    final area = scaleWindowRect(displayWorkArea(display), scale);
    final overlap = area.intersect(frame);
    if (overlap.isEmpty) continue;
    final pixels = overlap.width * overlap.height;
    if (pixels > bestArea) {
      bestArea = pixels;
      best = display;
    }
  }
  return best;
}

Rect scaleWindowRect(Rect rect, double scale) =>
    (rect.topLeft * scale) & (rect.size * scale);

/// 只返回能通过子窗口最小尺寸校验的布局。优先保留间距，再最大化
/// 每个窗口中可容纳的 16:9 画面。所有格子共用取整后的分界线。
List<Rect> desktopRoomGrid(Rect area, int count, int requestedGap) {
  if (count < 1 || area.isEmpty || !area.isFinite) return const [];
  final width = area.right.floor() - area.left.ceil();
  final height = area.bottom.floor() - area.top.ceil();
  final maxColumns = math.min(count, width ~/ desktopMinWindowSide);
  var columns = 0;
  var gap = -1;
  var bestVideoWidth = 0.0;
  for (var cols = 1; cols <= maxColumns; cols++) {
    final rows = (count / cols).ceil();
    if (rows * desktopMinWindowSide > height) continue;
    final maxGapX = (width - cols * desktopMinWindowSide) ~/ (cols + 1);
    final maxGapY = (height - rows * desktopMinWindowSide) ~/ (rows + 1);
    final spacing = math.min(requestedGap, math.min(maxGapX, maxGapY));
    final cellWidth = (width - (cols + 1) * spacing) / cols;
    final cellHeight = (height - (rows + 1) * spacing) / rows;
    final videoWidth = math.min(cellWidth, cellHeight * 16 / 9);
    if (spacing > gap || (spacing == gap && videoWidth > bestVideoWidth)) {
      columns = cols;
      gap = spacing;
      bestVideoWidth = videoWidth;
    }
  }
  if (columns == 0) return const [];
  final rows = (count / columns).ceil();
  double x(int i) => area.left.ceilToDouble() + ((width - gap) * i ~/ columns);
  double y(int i) => area.top.ceilToDouble() + ((height - gap) * i ~/ rows);
  return List.generate(count, (i) {
    final col = i % columns;
    final row = i ~/ columns;
    return Rect.fromLTRB(x(col) + gap, y(row) + gap, x(col + 1), y(row + 1));
  });
}
