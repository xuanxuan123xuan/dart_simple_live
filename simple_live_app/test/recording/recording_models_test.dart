import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';

void main() {
  test('session JSON preserves lifecycle and failure details', () {
    final session = RecordingSession(
      id: 'session-1',
      directory: '/tmp/session-1',
      roomId: 'room-1',
      roomTitle: 'Room',
      platform: 'test',
      mode: RecordingMode.videoOnly,
      createdAt: DateTime.utc(2026),
      status: RecordingStatus.interrupted,
      fileState: RecordingFileState.raw,
      failure: const RecordingError(
        code: RecordingErrorCode.native,
        message: 'capture stopped',
        nativeCode: -12,
        nativeErrorCode: 'mpv_recording_failed',
      ),
      phase: RecordingLifecycleState.failed,
    );
    final restored = RecordingSession.fromJson(
      jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>,
      session.directory,
    );
    expect(restored.fileState, RecordingFileState.raw);
    expect(restored.failure?.nativeCode, -12);
    expect(restored.failure?.nativeErrorCode, 'mpv_recording_failed');
    expect(restored.phase, RecordingLifecycleState.failed);
  });

  test('timeline matching requires independent frames', () {
    RecordingFingerprint frame(int milliseconds, String value) =>
        RecordingFingerprint(Duration(milliseconds: milliseconds), value);
    final timeline = matchRecordingTimeline(
      [frame(121000, 'a'), frame(122000, 'b'), frame(123000, 'c')],
      [frame(1000, 'a'), frame(2000, 'b'), frame(3000, 'c')],
    );
    expect(timeline?.confirmed, isTrue);
    expect(timeline?.mediaStart, const Duration(minutes: 2));
    expect(matchRecordingTimeline([frame(1, 'a')], [frame(1, 'a')]), isNull);
  });
}
