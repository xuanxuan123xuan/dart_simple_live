import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/live_room/player/mpv_ohos_controller.dart';
import 'package:simple_live_app/modules/live_room/player/mpv_ohos_player.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_bili_startup.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  const a = 'https://a.example/stream.flv?token=old';
  const renewed = 'https://a.example/stream.flv?token=new';
  const b = 'https://b.example/stream.flv';
  const hls = 'https://a.example/stream.m3u8';

  test('skip duplicate lines, include earlier lines and refresh only once', () {
    final startup = OhosBiliStartup();
    const lines = [a, renewed, b, hls];
    expect(startup.afterFailure(lines, 2), (line: 0, refresh: false));
    expect(startup.afterFailure(lines, 0), (line: 3, refresh: false));
    expect(startup.afterFailure(lines, 3), (line: null, refresh: true));
    expect(startup.afterFailure([b, renewed], 0), isNull);
  });

  test('single source refreshes immediately and then stops', () {
    final startup = OhosBiliStartup();
    expect(startup.afterFailure([a], 0)?.refresh, isTrue);
    expect(startup.afterFailure([renewed], 0), isNull);
    expect(OhosBiliStartup().afterFailure([], -1), isNull);
  });

  test('recent source matches fresh URLs only in the same room and quality',
      () {
    final cache = OhosBiliRecentLines();
    final now = DateTime(2026);
    const key = ('room', '10000');
    cache.remember(key, a, now);
    expect(cache.find(key, [hls, b, renewed], now), 2);
    expect(cache.find(key, [hls, b], now), isNull);
    expect(cache.find(('other', '10000'), [a], now), isNull);
    expect(cache.find(('room', '400'), [a], now), isNull);
    cache.forgetFailed(key, b);
    expect(cache.find(key, [a], now), 0);
    cache.forgetFailed(key, renewed);
    expect(cache.find(key, [a], now), isNull);
    cache.remember(key, b, now);
    expect(cache.find(key, [b], now.add(OhosBiliRecentLines.lifetime)), isNull);
  });

  group('mpv first frame', () {
    late MpvOhosVideoController controller;
    late List<String> errors;
    late List<int> retries;
    late Completer<bool> recovery;

    setUp(() {
      Get.put<AppSettingsController>(_Settings());
      errors = [];
      retries = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const method = MethodChannel('simple_live/ohos_mpv');
      const events = MethodChannel('simple_live/ohos_mpv_events');
      messenger.setMockMethodCallHandler(events, (_) async => null);
      messenger.setMockMethodCallHandler(method, (call) async {
        if (call.method == 'create') {
          return {'playerId': 42, 'textureId': 3, 'generation': 7};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(method, null);
        messenger.setMockMethodCallHandler(events, null);
        Get.reset();
      });
    });

    Future<void> open(WidgetTester tester, int revision) async {
      if (revision == 1) recovery = Completer<bool>();
      await tester.pumpWidget(MaterialApp(
        home: MpvOhosPlayer(
          url: revision == 1 ? a : b,
          revision: revision,
          sessionGeneration: 1,
          requestedPlaybackProfile: 'stable',
          initialVolume: 1,
          onControllerReady: (value) =>
              controller = value as MpvOhosVideoController,
          onStartupError: (id) {
            retries.add(id);
            return recovery.future;
          },
          onError: errors.add,
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(controller.value.isInitialized, isTrue);
    }

    testWidgets('keeps loading until exhausted and never retries twice',
        (tester) async {
      await open(tester, 1);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      await messenger.handlePlatformMessage(
        'simple_live/ohos_mpv_events',
        const StandardMethodCodec().encodeSuccessEnvelope({
          'playerId': 42,
          'gen': 7,
          'kind': 'event',
          'name': 'end-file',
          'value': 'error',
          'code': -13,
        }),
        (_) {},
      );
      await tester.pump();
      expect(retries, [1]);
      controller.onFatal!('duplicate');
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('播放失败'), findsNothing);
      expect(retries, [1]);
      recovery.complete(false);
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('播放失败'), findsOneWidget);
      expect(find.textContaining('live stream'), findsNothing);
      expect(errors, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('old failure cannot overwrite a new revision', (tester) async {
      await open(tester, 1);
      controller.onFatal!('failed');
      await open(tester, 2);
      recovery.complete(false);
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('播放失败'), findsNothing);
      expect(retries, [1]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('success switches quietly and later errors use normal recovery',
        (tester) async {
      await open(tester, 1);
      controller.onFatal!('failed');
      recovery.complete(true);
      await tester.pump();
      expect(find.textContaining('播放失败'), findsNothing);
      await open(tester, 2);
      controller.onFirstFrameDecoded!();
      controller.onFatal!('interrupted');
      await tester.pump();
      expect(retries, [1]);
      expect(errors, ['interrupted']);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
