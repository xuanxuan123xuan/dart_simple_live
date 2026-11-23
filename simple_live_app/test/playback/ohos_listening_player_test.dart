import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_listening_player.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:video_player/video_player.dart';

void main() {
  test('AVPlayer path reports video-track and recording-style gating', () {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse('https://example.test/live.m3u8'),
    );
    addTearDown(controller.dispose);
    final player = AvPlayerListeningPlayer(controller);

    expect(player.supportsVideoTrackSwitch, isFalse);
    expect(
      () => player.setVideoEnabled(false),
      throwsA(isA<UnsupportedError>()),
    );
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
