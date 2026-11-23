/// Pure MPV recording helpers used by the future native OHOS adapter.
///
/// The adapter itself stays behind [RecordingMpvBridge]. This file intentionally
/// contains no media_kit or FFI imports so recording management remains usable
/// in the HarmonyOS test target.
export 'recording_models.dart'
    show RecordingFingerprint, parseRecordingFingerprints,
        matchRecordingTimeline, verifyRecordingTimeline;

enum MpvRecordingState { idle, starting, recording, stopping, failed }

bool isMpvRecordingFailureLog({
  required String prefix,
  required String text,
  required String level,
}) {
  final message = text.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  final component = prefix.toLowerCase();
  final severity = level.toLowerCase();
  final severe = severity == 'error' || severity == 'fatal';
  final warning = severe || severity == 'warn' || severity == 'warning';
  const notice = 'this is an experimental feature. output files might be '
      'broken or not play correctly with various players (including mpv itself).';
  if (component.contains('recorder') && !severe && message == notice) {
    return false;
  }
  final failure = message.contains('error') ||
      message.contains('fail') ||
      message.contains('cannot') ||
      message.contains('unable') ||
      message.contains('invalid');
  return (component.contains('recorder') && warning) ||
      (message.contains('stream-record') && warning && failure) ||
      (message.contains('disabling recording') && severe);
}

bool isMpvRecordingTimelineFailureLog({
  required String prefix,
  required String text,
  required String level,
}) {
  final severity = level.toLowerCase();
  final severe = severity == 'error' || severity == 'fatal';
  final warning = severe || severity == 'warn' || severity == 'warning';
  final component = prefix.toLowerCase();
  final message = text.toLowerCase();
  return (component == 'fingerprint' && severe) ||
      (component == 'vf' &&
          warning &&
          (message.contains('simplelive_recording') ||
              message.contains('simplelive_capture_pixels')) &&
          (message.contains('disabling') || message.contains('fail')));
}
