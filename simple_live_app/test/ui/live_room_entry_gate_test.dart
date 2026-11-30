import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final page = File('lib/modules/live_room/live_room_page.dart')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');

  test('HarmonyOS live room uses the libmpv widget by default', () {
    expect(page, contains('child: MpvOhosPlayer('));
    expect(page, isNot(contains('child: OhosVideoPlayer(')));
  });

  test('listening controls expose capability and unavailable state', () {
    expect(
      page,
      contains('if (!compact && controller.ohosListeningPlayer != null)'),
    );
    expect(
      page,
      contains('if (controller.ohosListeningPlayer != null)\n            ListTile('),
    );
    expect(page, contains('enabled: controller.canToggleListeningMode'));
    expect(page, contains("'听播不可用'"));
  });

  test('listening mode keeps the libmpv controller alive under the panel', () {
    expect(page, contains('child: Offstage('));
    expect(page, contains('offstage: controller.listeningMode.value'));
    expect(page, contains('Positioned.fill('));
    expect(page, contains('child: _buildOhosListeningPanel('));
  });
}
