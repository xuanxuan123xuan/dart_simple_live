import 'package:simple_live_core/simple_live_core.dart';
import 'package:video_player_ohos/video_player_ohos.dart';

const String ohosStablePlaybackProfileValue = 'stable';
const String ohosLowLatencyExperimentalProfileValue = 'lowLatencyExperimental';

enum OhosPlaybackProfileDecisionReason {
  stableRequested,
  experimentalEnabled,
  capabilityUnavailable,
  unsupportedProtocol,
  sessionFallback,
}

class OhosPlaybackProfileDecision {
  const OhosPlaybackProfileDecision({
    required this.profile,
    required this.reason,
  });

  final OhosPlaybackProfile profile;
  final OhosPlaybackProfileDecisionReason reason;

  bool get isExperimental =>
      profile == OhosPlaybackProfile.lowLatencyExperimental;
}

/// Resolves the native HarmonyOS playback profile without guessing support.
///
/// The experiment only touches `preferredBufferDuration`, so it is kept away
/// from segmented sources: HLS buffers per segment and RTMP sits outside the
/// AVPlayer live path, so both keep the stable policy. Progressive/FLV-style
/// and unclassified HTTP(S) live sources are eligible, because on HarmonyOS
/// the stable profile passes an empty `media.PlaybackStrategy` to AVPlayer
/// (see buildLivePlaybackStrategy in the plugin's VideoPlayer.ets) and
/// follows the system buffering policy, which in practice lets a live room
/// start with audio while the first video frame is still buffering.
OhosPlaybackProfileDecision resolveOhosPlaybackProfile({
  required String requestedProfile,
  required String source,
  required bool lowLatencyExperimentalSupported,
  required bool disabledForSession,
}) {
  if (requestedProfile != ohosLowLatencyExperimentalProfileValue) {
    return const OhosPlaybackProfileDecision(
      profile: OhosPlaybackProfile.stable,
      reason: OhosPlaybackProfileDecisionReason.stableRequested,
    );
  }
  if (disabledForSession) {
    return const OhosPlaybackProfileDecision(
      profile: OhosPlaybackProfile.stable,
      reason: OhosPlaybackProfileDecisionReason.sessionFallback,
    );
  }
  if (!lowLatencyExperimentalSupported) {
    return const OhosPlaybackProfileDecision(
      profile: OhosPlaybackProfile.stable,
      reason: OhosPlaybackProfileDecisionReason.capabilityUnavailable,
    );
  }

  final uri = Uri.tryParse(source);
  final isHttp = uri != null &&
      (uri.scheme.toLowerCase() == 'http' ||
          uri.scheme.toLowerCase() == 'https');
  final protocol = classifyLiveStreamProtocol(source);
  final segmented =
      protocol == LiveStreamProtocol.hls || protocol == LiveStreamProtocol.rtmp;
  if (!isHttp || segmented) {
    return const OhosPlaybackProfileDecision(
      profile: OhosPlaybackProfile.stable,
      reason: OhosPlaybackProfileDecisionReason.unsupportedProtocol,
    );
  }
  return const OhosPlaybackProfileDecision(
    profile: OhosPlaybackProfile.lowLatencyExperimental,
    reason: OhosPlaybackProfileDecisionReason.experimentalEnabled,
  );
}
