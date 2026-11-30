import 'package:video_player/video_player.dart';

import 'mpv_ohos_controller.dart';

/// Minimal playback surface required by the listening session.
///
/// Implementations must change only the video track when that capability is
/// available. Pausing the whole player is not a valid implementation because
/// listening mode must keep the audio clock running.
abstract interface class OhosListeningPlayer {
  Future<void> setVideoEnabled(bool enabled);

  Future<void> play();

  Future<void> pause();

  Future<void> setVolume(double volume);

  bool get isInitialized;

  bool get isPlaying;

  bool get isBuffering;

  /// Whether [setVideoEnabled] can change the native video track.
  ///
  /// Implementations must opt in explicitly. This keeps a new adapter from
  /// exposing listening mode before it has a real native track switch.
  bool get supportsVideoTrackSwitch => false;

  /// Human-readable capability explanation for the UI.
  String? get videoTrackSwitchUnavailableReason =>
      supportsVideoTrackSwitch ? null : '当前播放器不支持切换视频轨道';
}

/// Adapter for the HarmonyOS AVPlayer-backed [VideoPlayerController].
///
/// The current AVPlayer plugin does not expose a video-track selector. The
/// capability remains explicit so callers can disable the listening entry
/// without pausing or otherwise disturbing video playback.
final class AvPlayerListeningPlayer implements OhosListeningPlayer {
  AvPlayerListeningPlayer(this.controller);

  final VideoPlayerController controller;

  @override
  bool get supportsVideoTrackSwitch => false;

  @override
  String? get videoTrackSwitchUnavailableReason =>
      'HarmonyOS AVPlayer 不支持切换视频轨道，听播模式暂不可用';

  @override
  Future<void> setVideoEnabled(bool enabled) {
    throw UnsupportedError(
      'HarmonyOS AVPlayer 不支持切换视频轨道，听播模式暂不可用',
    );
  }

  @override
  Future<void> play() => controller.play();

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> setVolume(double volume) => controller.setVolume(volume);

  @override
  bool get isInitialized => controller.value.isInitialized;

  @override
  bool get isPlaying => controller.value.isPlaying;

  @override
  bool get isBuffering => controller.value.isBuffering;
}

/// Adapter for the libmpv-backed HarmonyOS controller.
final class MpvListeningPlayer implements OhosListeningPlayer {
  MpvListeningPlayer(this.controller);

  final MpvOhosVideoController controller;

  @override
  bool get supportsVideoTrackSwitch => true;

  @override
  String? get videoTrackSwitchUnavailableReason => null;

  @override
  Future<void> setVideoEnabled(bool enabled) =>
      controller.setVideoEnabled(enabled);

  @override
  Future<void> play() => controller.play();

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> setVolume(double volume) => controller.setVolume(volume);

  @override
  bool get isInitialized => controller.value.isInitialized;

  @override
  bool get isPlaying => controller.value.isPlaying;

  @override
  bool get isBuffering => controller.value.isBuffering;
}
