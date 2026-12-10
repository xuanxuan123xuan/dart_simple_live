import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/background_playback_service.dart';
import 'package:video_player/video_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('simple_live/background_playback_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('listening enables background playback independently of video setting',
      () {
    expect(
      shouldEnableBackgroundPlayback(
        listening: true,
        allowBackgroundPlayback: false,
      ),
      isTrue,
    );
    expect(
      shouldEnableBackgroundPlayback(
        listening: false,
        allowBackgroundPlayback: false,
      ),
      isFalse,
    );
    expect(
      shouldEnableBackgroundPlayback(
        listening: false,
        allowBackgroundPlayback: true,
      ),
      isTrue,
    );
  });

  test('video background setting cannot stop an active listening session',
      () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    final service = BackgroundPlaybackService.test(channel: channel);
    final controller = VideoPlayerController.networkUrl(
      Uri.parse('https://example.test/live.m3u8'),
    );
    addTearDown(controller.dispose);
    controller.value = controller.value.copyWith(
      isInitialized: true,
      isPlaying: true,
    );
    service.attachOhosController(controller);

    await service.syncOhosPlayback(
      playing: true,
      listening: true,
      allowBackgroundPlayback: false,
    );
    await service.syncOhosEnabled(false);
    expect(calls, ['start']);

    await service.syncOhosPlayback(
      playing: true,
      listening: false,
      allowBackgroundPlayback: false,
    );
    expect(calls, ['start', 'stop']);
    service.detachOhosController(controller);
  });

  test('serializes stop behind an in-flight start', () async {
    final calls = <String>[];
    final startGate = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') {
        await startGate.future;
      }
      return null;
    });
    final service = BackgroundPlaybackService.test(channel: channel);

    final start = service.start();
    await Future<void>.delayed(Duration.zero);
    final stop = service.stop();
    await Future<void>.delayed(Duration.zero);

    expect(calls, ['start']);
    startGate.complete();
    await Future.wait([start, stop]);
    expect(calls, ['start', 'stop']);
  });

  test('release is ordered after pending playback commands', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    final service = BackgroundPlaybackService.test(channel: channel);

    await service.start();
    await service.stop();
    await service.release();

    expect(calls, ['start', 'stop', 'release']);
  });

  test('sends current room metadata to the OHOS media session', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return null;
    });
    final service = BackgroundPlaybackService.test(channel: channel);

    await service.updateMetadata(
      assetId: 'douyin:123',
      siteId: 'douyin',
      roomId: '123',
      title: '直播标题',
      artist: '主播',
      album: '抖音',
      artwork: ' https://example.com/cover.jpg ',
    );

    expect(received?.method, 'updateMetadata');
    expect(received?.arguments, {
      'assetId': 'douyin:123',
      'siteId': 'douyin',
      'roomId': '123',
      'title': '直播标题',
      'artist': '主播',
      'album': '抖音',
      'artwork': 'https://example.com/cover.jpg',
    });
  });

  test('does not send OHOS metadata on other platforms', () async {
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      callCount++;
      return null;
    });
    final service = BackgroundPlaybackService.test(
      channel: channel,
      ohos: false,
    );

    await service.updateMetadata(
      assetId: 'room',
      siteId: 'douyin',
      roomId: '123',
      title: 'title',
      artist: 'artist',
      album: 'site',
    );

    expect(callCount, 0);
  });
}
