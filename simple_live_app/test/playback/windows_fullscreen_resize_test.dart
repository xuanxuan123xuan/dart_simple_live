import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';

class _Player
    with PlayerMixin, PlayerStateMixin, PlayerDanmakuMixin, PlayerSystemMixin {}

void main() {
  const channel = MethodChannel('simple_live/windows_fullscreen');

  testWidgets('Windows switches layout on resize before the native reply',
      (tester) async {
    final player = _Player();
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    var reply = Completer<bool>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'completeEnter' || await reply.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final enter = player.enterFullScreen();
    await tester.idle();
    expect(calls, ['enter']);
    expect(player.fullScreenState.value, isFalse);
    player.applyPendingWindowsFullscreen();
    expect(player.fullScreenState.value, isTrue);
    reply.complete(true);
    await tester.idle();
    await tester.pump();
    await enter;
    expect(calls, ['enter', 'completeEnter']);

    reply = Completer<bool>();
    final exit = player.exitFull();
    await tester.idle();
    expect(calls.last, 'exit');
    expect(player.fullScreenState.value, isTrue);
    player.applyPendingWindowsFullscreen();
    expect(player.fullScreenState.value, isFalse);
    reply.complete(true);
    await tester.idle();
    await tester.pump();
    await exit;
  }, skip: !Platform.isWindows);
}
