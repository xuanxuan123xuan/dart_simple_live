import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_video_player.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  testWidgets('the latest room waits for the previous AVPlayer to release',
      (tester) async {
    final previousPlatform = VideoPlayerPlatform.instance;
    final platform = _DelayedReleasePlatform();
    VideoPlayerPlatform.instance = platform;
    addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);
    final playerErrors = <String>[];
    var detachCount = 0;

    Future<void> openRoom(int room) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: OhosVideoPlayer(
            url: 'https://example.com/room$room.flv',
            revision: room,
            sessionGeneration: room,
            requestedPlaybackProfile: 'stable',
            initialVolume: 1,
            onError: playerErrors.add,
            onControllerDisposed: (_) => detachCount++,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    await openRoom(1);
    expect(platform.created, ['https://example.com/room1.flv']);

    await openRoom(2);
    await tester.pumpWidget(const SizedBox.shrink());
    await openRoom(3);
    expect(playerErrors, isEmpty);
    expect(detachCount, 1);
    expect(platform.created, ['https://example.com/room1.flv']);
    expect(platform.disposed, [1]);

    platform.firstRelease.complete();
    await tester.pump();
    expect(platform.created, [
      'https://example.com/room1.flv',
      'https://example.com/room3.flv',
    ]);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

class _DelayedReleasePlatform extends VideoPlayerPlatform {
  final firstRelease = Completer<void>();
  final created = <String?>[];
  final disposed = <int>[];
  final _events = <int, StreamController<VideoEvent>>{};

  @override
  Future<void> init() async {}

  @override
  Future<int> create(DataSource dataSource) async {
    created.add(dataSource.uri);
    final textureId = created.length;
    _events[textureId] = StreamController<VideoEvent>(onCancel: () async {})
      ..add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: Duration.zero,
        size: const Size(1920, 1080),
      ));
    return textureId;
  }

  @override
  Future<void> dispose(int textureId) async {
    disposed.add(textureId);
    unawaited(_events.remove(textureId)?.close());
    if (textureId == 1) await firstRelease.future;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) => _events[textureId]!.stream;

  @override
  Widget buildView(int textureId) => const SizedBox.shrink();

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> seekTo(int textureId, Duration position) async {}

  @override
  Future<Duration> getPosition(int textureId) async => Duration.zero;

  @override
  Future<void> pause(int textureId) async {}

  @override
  Future<void> play(int textureId) async {}

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async {}
}
