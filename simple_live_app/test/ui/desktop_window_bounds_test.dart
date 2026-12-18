import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:simple_live_app/app/desktop_startup_args.dart';
import 'package:simple_live_app/app/desktop_window_bounds.dart';

void main() {
  test('mixed DPI uses the screen containing most of the source window', () {
    const primary = Display(id: 'a', size: Size(1920, 1080), scaleFactor: 1);
    const other = Display(
      id: 'b',
      visiblePosition: Offset(1280, 0),
      size: Size(1440, 900),
      scaleFactor: 1.5,
    );
    const window = Rect.fromLTWH(1340, 20, 500, 400);
    expect(displayForWindow([primary, other], window, windowsPixelRatio: 1.5),
        other);
    expect(displayForWindow([other, primary], window, windowsPixelRatio: 1),
        primary);
    expect(
        displayForWindow(
            [primary, other], const Rect.fromLTWH(-500, 0, 300, 300)),
        isNull);
  });

  test('a tall display stacks windows and keeps the negative monitor origin',
      () {
    const area = Rect.fromLTWH(-800, 28, 800, 1200);
    final tiles = desktopRoomGrid(area, 2, 2);
    expect(tiles, [
      const Rect.fromLTRB(-798, 30, -2, 627),
      const Rect.fromLTRB(-798, 629, -2, 1226),
    ]);
  });

  test('odd dimensions share rounded edges and preserve requested spacing', () {
    const area = Rect.fromLTWH(10, 20, 1365, 721);
    for (final gap in [0, 1, 2, 24]) {
      final tiles = desktopRoomGrid(area, 4, gap);
      expect(tiles, hasLength(4));
      expect(tiles[1].left - tiles.first.right, gap);
      expect(tiles[2].top - tiles.first.bottom, gap);
      expect(tiles.last.right, area.right - gap);
      expect(tiles.last.bottom, area.bottom - gap);
    }
  });

  test('reduces margins only when necessary, never launches rejected bounds',
      () {
    const area = Rect.fromLTWH(0, 0, 1024, 560);
    final tiles = desktopRoomGrid(area, 4, 24);
    expect(tiles, hasLength(4));
    expect(tiles.last.height, desktopMinWindowSide);
    expect(desktopRoomGrid(area, 7, 2), isEmpty);
    expect(desktopRoomGrid(const Rect.fromLTWH(0, 0, 559, 559), 2, 0), isEmpty);
    expect(desktopRoomGrid(const Rect.fromLTWH(0, 0, 1600, 620), 8, 2),
        hasLength(8));
  });

  test('grid tiles round-trip through secondary startup without overlap', () {
    addTearDown(() => DesktopStartupArgs.initialize([]));
    const area = Rect.fromLTWH(-1537, 20, 1537, 833);
    for (var count = 2; count <= 10; count++) {
      final tiles = desktopRoomGrid(area, count, 2);
      expect(tiles, hasLength(count));
      for (final (i, rect) in tiles.indexed) {
        expect(area.intersect(rect), rect);
        expect(tiles.take(i).any(rect.overlaps), isFalse);
        DesktopStartupArgs.initialize([
          DesktopStartupArgs.windowLeftArg,
          rect.left.round().toString(),
          DesktopStartupArgs.windowTopArg,
          rect.top.round().toString(),
          DesktopStartupArgs.windowWidthArg,
          rect.width.round().toString(),
          DesktopStartupArgs.windowHeightArg,
          rect.height.round().toString(),
          DesktopStartupArgs.windowScaleArg,
          '1.25',
        ]);
        expect(DesktopStartupArgs.startupWindowBounds, rect);
        expect(DesktopStartupArgs.startupWindowScale, 1.25);
      }
    }
  });

  test('macOS content view and Linux start with a 1280x800 client area', () {
    final xib = File('macos/Runner/Base.lproj/MainMenu.xib').readAsStringSync();
    final window =
        xib.substring(xib.indexOf('customClass="MainFlutterWindow"'));
    for (final key in ['contentRect', 'frame']) {
      expect(window,
          matches(RegExp('<rect key="$key" [^>]*width="1280" height="800"')));
    }
    expect(
      File('linux/runner/my_application.cc').readAsStringSync(),
      contains('gtk_window_set_default_size(window, 1280, 800)'),
    );
  });

  test('macOS centers the full frame in logical pixels on a Retina display',
      () {
    const display = Display(
      id: 'retina',
      scaleFactor: 2,
      size: Size(1512, 982),
      visiblePosition: Offset(0, 38),
      visibleSize: Size(1512, 880),
    );
    final area = windowPlacementArea(display, isLinux: false);
    expect(
      centeredWindowBounds(area, const Size(1280, 828)),
      const Rect.fromLTWH(116, 64, 1280, 828),
    );
  });

  test('macOS keeps the entire window above the Dock on a small display', () {
    const display = Display(
      id: 'external',
      size: Size(1280, 800),
      visiblePosition: Offset(-1280, 24),
      visibleSize: Size(1280, 704),
    );
    final area = windowPlacementArea(display, isLinux: false);
    expect(
      centeredWindowBounds(area, const Size(1280, 828)),
      const Rect.fromLTWH(-1280, 24, 1280, 704),
    );
  });

  test('Linux leaves room for decorations on a scaled desktop', () {
    const display = Display(
      id: 'linux',
      size: Size(1024, 768),
      visiblePosition: Offset(0, 32),
      visibleSize: Size(1024, 736),
    );
    final area = windowPlacementArea(display, isLinux: true);
    final bounds = centeredWindowBounds(area, const Size(1280, 800));
    expect(bounds, const Rect.fromLTWH(0, 32, 1008, 672));
  });

  test('Linux retains its default size when the desktop has enough room', () {
    const display = Display(id: 'linux', size: Size(1920, 1080));
    final area = windowPlacementArea(display, isLinux: true);
    final bounds = centeredWindowBounds(area, const Size(1280, 800));
    expect(bounds.size, const Size(1280, 800));
    expect(bounds.center, area.center);
  });
}
