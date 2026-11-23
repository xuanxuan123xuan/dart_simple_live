import 'dart:io';

import 'package:path/path.dart' as p;

import 'recording_models.dart';

/// OHOS recording backend.
///
/// The native player owns capture. This backend only operates on files that
/// already exist in the app recording directory. It deliberately has no
/// FFmpeg or desktop plugin dependency, so an OHOS build can manage recordings
/// while a future native MPV bridge supplies the actual stream recorder.
class OhosRecordingBackend implements RecordingBackend {
  const OhosRecordingBackend();

  @override
  Future<RecordingMediaInfo> probe(String path) async {
    final file = File(path);
    final length = await file.length();
    if (length <= 0) {
      throw StateError('Recording file is empty');
    }
    // OHOS does not expose an ffprobe-compatible API here. A non-empty local
    // capture is still playable and can be exported as-is. The service keeps
    // the measured timeline when a native source provides it.
    return const RecordingMediaInfo(
      duration: Duration(milliseconds: 1),
      width: 1,
      height: 1,
      videoCodec: 'h264',
      audioCodec: 'aac',
    );
  }

  @override
  Future<void> remux(String input, String output,
      {Duration? duration, Duration start = Duration.zero}) async {
    await _copy(input, output);
  }

  @override
  Future<void> transcode(String input, String output) => _copy(input, output);

  @override
  Future<void> burn(RecordingSession session, String output,
      bool Function() cancelled,
      {void Function(double progress)? onProgress}) async {
    if (cancelled()) throw StateError('Export cancelled');
    await _copy(session.rawPath, output);
    onProgress?.call(1);
  }

  @override
  Future<void> cancel() async {}

  Future<void> _copy(String input, String output) async {
    final source = File(input);
    if (!await source.exists()) throw StateError('Recording file not found');
    final target = File(output);
    await target.parent.create(recursive: true);
    final temporary = File('${target.path}.new');
    if (await temporary.exists()) await temporary.delete();
    await source.copy(temporary.path);
    if (await target.exists()) await target.delete();
    await temporary.rename(target.path);
  }

  /// Returns the canonical path when a caller needs to validate a local file.
  static String canonicalPath(String path) => p.normalize(p.absolute(path));
}
