import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('book mode fullscreen keeps the video and chat in separate panes', () {
    final page = File(
      'lib/modules/live_room/live_room_page.dart',
    ).readAsStringSync();
    final controller = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();

    expect(
      page,
      contains('buildBookModeUI(context, duoLayout, fullscreen: true)'),
    );
    expect(page, contains('_buildBookFullscreenContentPane'));
    expect(page, contains('_buildHorizontalBookModeUI'));
    expect(controller, contains('IphoneDuoPostureService.instance.layout.value'));
    expect(
      controller,
      contains('if (!iphoneDuoBookMode &&'),
    );
  });

  test('single pane remains the fallback for non-book postures', () {
    final page = File(
      'lib/modules/live_room/live_room_page.dart',
    ).readAsStringSync();

    expect(page, contains('duoLayout.isBookMode'));
    expect(page, contains(': buildMediaPlayer()'));
  });
}
