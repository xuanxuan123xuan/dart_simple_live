import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final page = File('lib/modules/live_room/live_room_page.dart')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');

  test('HarmonyOS live room uses the AVPlayer widget by default', () {
    expect(page, contains('child: OhosVideoPlayer('));
    expect(page, isNot(contains('child: MpvOhosPlayer(')));
  });

  test('listening controls are rendered only for a capable player', () {
    expect(
      page,
      contains('if (!compact && controller.listeningPlaybackAvailable)'),
    );
    expect(
      page,
      contains('if (controller.listeningPlaybackAvailable)\n            ListTile('),
    );
    expect(page, contains('enabled: controller.canToggleListeningMode'));
  });
}
