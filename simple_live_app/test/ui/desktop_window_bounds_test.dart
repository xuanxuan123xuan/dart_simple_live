import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:simple_live_app/app/desktop_window_bounds.dart';

void main() {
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
