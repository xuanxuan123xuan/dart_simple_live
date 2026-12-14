import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_listening_player.dart';
import 'package:simple_live_app/modules/live_room/player/mpv_ohos_controller.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:video_player/video_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AVPlayer path reports video-track and recording-style gating', () {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse('https://example.test/live.m3u8'),
    );
    addTearDown(controller.dispose);
    final player = AvPlayerListeningPlayer(controller);

    expect(player.supportsVideoTrackSwitch, isFalse);
    expect(
      player.videoTrackSwitchUnavailableReason,
      contains('AVPlayer'),
    );
    expect(
      () => player.setVideoEnabled(false),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('libmpv path writes the video-track property', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('simple_live/ohos_mpv'),
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('simple_live/ohos_mpv'),
        null,
      ),
    );

    final controller = MpvOhosVideoController(
      url: 'https://example.test/live.m3u8',
    );
    final player = MpvListeningPlayer(controller);

    expect(player.supportsVideoTrackSwitch, isTrue);
    expect(player.videoTrackSwitchUnavailableReason, isNull);
    await player.setVideoEnabled(false);

    expect(calls, hasLength(1));
    expect(calls.single.method, 'setProperty');
    expect(calls.single.arguments, {
      'name': 'vid',
      'value': 'no',
      'playerId': -1,
      'generation': -1,
    });
  });

  test('missing native ABI disables recording even when stream-record is listed',
      () {
    final capabilities = RecordingCapabilities.fromNative(
      const {'streamRecord': true},
    );

    expect(capabilities.supported, isFalse);
    expect(capabilities.reason, contains('Native'));
  });
}
