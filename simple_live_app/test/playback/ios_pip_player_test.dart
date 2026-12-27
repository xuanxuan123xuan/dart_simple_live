import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_app/services/player_resource_lifecycle.dart';

class _Player extends Fake implements Player {
  @override
  PlayerState get state => const PlayerState(playing: true);

  @override
  Future<int> get handle async => 42;

  int opens = 0;
  @override
  Future<void> open(Playable playable, {bool play = true}) async => opens++;
}

class _Room
    with PlayerMixin, PlayerStateMixin, PlayerDanmakuMixin, PlayerSystemMixin {
  @override
  final _Player player = _Player();

  @override
  bool get backgroundPlaybackAllowed => iosPipActive.value;

  @override
  Future<void> ensurePlayerViewReady() async {}

  int exits = 0;
  @override
  Future<void> exitFull() async {
    exits++;
    await Future<void>.delayed(const Duration(milliseconds: 32));
    fullScreenState.value = false;
  }
}

void main() {
  const channel = MethodChannel('simple_live/ios_pip');
  const video = ValueKey('inline video');
  late _Room room;
  late List<String> calls;
  late Completer<bool> accepted;
  late bool hiddenAtStart;
  late int taps;

  Future<void> mount(WidgetTester tester, {bool fullscreen = false}) async {
    room = _Room()
      ..playerViewReady.value = true
      ..fullScreenState.value = fullscreen;
    calls = [];
    accepted = Completer<bool>();
    hiddenAtStart = false;
    taps = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'check') return false;
      if (call.method == 'start') {
        hiddenAtStart =
            !room.fullScreenState.value && find.byKey(video).evaluate().isEmpty;
        return accepted.future;
      }
      return null;
    });
    addTearDown(() {
      PlayerRetirementCoordinator.shared.retire(
        room.playerLifecycleInstanceId,
        Future<void>.value(),
      );
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(MaterialApp(
      builder: FlutterSmartDialog.init(),
      home: Column(children: [
        SizedBox(
          width: 320,
          height: 180,
          child: Obx(() => IosPipPlayerSurface(
                hidden: room.hideInlinePlayerForIosPip,
                loading: room.iosPipStarting.value,
                child: GestureDetector(
                  key: video,
                  onTap: () => taps++,
                  child: const ColoredBox(color: Colors.red),
                ),
              )),
        ),
        const Text('聊天'),
      ]),
    ));
  }

  for (final fullscreen in [true, false]) {
    testWidgets('PiP hides only the inline player (fullscreen=$fullscreen)',
        (tester) async {
      await mount(tester, fullscreen: fullscreen);
      final original = tester.element(find.byKey(video));
      final start = room.startIosPip();
      await room.startIosPip();
      expect(calls, isEmpty);
      if (fullscreen) {
        await tester.pump();
        expect(find.byKey(video), findsOneWidget);
        expect(find.text('小窗加载中'), findsNothing);
        expect(calls, isEmpty);
      }
      await tester.pump(const Duration(milliseconds: 32));
      expect(calls, ['check', 'start']);
      expect(hiddenAtStart, isTrue);
      expect(find.text('小窗加载中'), findsOneWidget);
      expect(find.text('聊天'), findsOneWidget);
      accepted.complete(true);
      await start;
      await tester.pump();
      expect(find.text('小窗加载中'), findsNothing);
      expect(room.exits, fullscreen ? 1 : 0);
      expect(room.iosPipActive.value, isTrue);
      expect(find.text('聊天'), findsOneWidget);
      final surface = find.byType(IosPipPlayerSurface);
      expect(tester.getSize(surface), const Size(320, 180));
      expect(
          tester
              .widget<ColoredBox>(find.descendant(
                of: surface,
                matching: find.byType(ColoredBox),
              ))
              .color,
          Colors.black);
      await tester.tapAt(tester.getCenter(surface));
      expect(taps, 0);
      expect(original.mounted, isTrue);
      await room.openListeningMedia(Media('https://example.invalid/live'));
      expect(room.player.opens, 1);

      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('stopped', {
          'handle': 42,
          'restoring': fullscreen,
        })),
        (_) {},
      );
      await tester.pump();
      expect(room.fullScreenState.value, isFalse);
      expect(room.iosPipActive.value, isFalse);
      expect(tester.element(find.byKey(video)), same(original));
      await tester.tap(find.byKey(video));
      expect(taps, 1);
      await room.closeListeningSession();
    });
  }

  testWidgets('failed PiP startup restores the inline player', (tester) async {
    await mount(tester);
    final start = room.startIosPip();
    await tester.pump();
    expect(find.text('小窗加载中'), findsOneWidget);
    expect(calls, ['check', 'start']);
    accepted.complete(false);
    await start;
    await tester.pump();
    expect(room.iosPipActive.value, isFalse);
    expect(find.text('小窗加载中'), findsNothing);
    expect(find.byKey(video), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await room.closeListeningSession();
  });

  testWidgets('leaving during fullscreen exit cancels PiP', (tester) async {
    await mount(tester, fullscreen: true);
    final start = room.startIosPip();
    await room.closeListeningSession();
    await tester.pump(const Duration(milliseconds: 32));
    await start;
    expect(calls, isEmpty);
    expect(room.iosPipActive.value, isFalse);
  });
}
