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

  test('listening entry lives in the top-right more sheet', () {
    expect(
      page,
      isNot(
        contains('if (!compact && controller.ohosListeningPlayer != null)'),
      ),
    );
    expect(
      page,
      isNot(contains('if (controller.ohosListeningPlayer != null)\n            ListTile(')),
    );
    expect(
      page,
      contains("key: const ValueKey('live-listening-mode-entry')"),
    );
    expect(page, contains("title: Text(listening ? '返回视频' : '听直播')"));
    expect(page, contains('enabled: canToggle,'));
    expect(
      page.indexOf("key: const ValueKey('live-listening-mode-entry')"),
      greaterThan(page.indexOf('void showMore()')),
    );
  });

  test('listening mode keeps the libmpv controller alive under the panel', () {
    expect(page, contains('child: Offstage('));
    expect(page, contains('offstage: controller.listeningMode.value'));
    expect(page, contains('Positioned.fill('));
    expect(page, contains('child: _buildOhosListeningPanel('));
  });
}
