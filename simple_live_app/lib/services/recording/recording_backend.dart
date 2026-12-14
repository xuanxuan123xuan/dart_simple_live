import 'dart:io';
import 'dart:typed_data';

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
  Future<RecordingMediaInfo> probe(String path, {DateTime? startedAt}) async {
    final file = File(path);
    final stat = await file.stat();
    if (stat.size <= 0 || stat.type != FileSystemEntityType.file) {
      throw StateError('Recording file is empty');
    }
    // A stream interrupted before finalization may lack Segment/Info/Duration.
    // Use the raw file's last write, never the time the list is opened.
    final handle = await file.open();
    Duration? duration;
    try {
      duration = _mkvDuration(await handle.read(64 * 1024));
    } finally {
      await handle.close();
    }
    return RecordingMediaInfo(
      duration: duration ??
          (startedAt != null && stat.modified.isAfter(startedAt)
              ? stat.modified.difference(startedAt)
              : Duration.zero),
      width: 1,
      height: 1,
      videoCodec: 'ohos-capture',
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
  Future<void> burn(
      RecordingSession session, String output, bool Function() cancelled,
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

// Walk the bounded header only. SeekHead entries also contain element IDs,
// so a byte search can mistake a pointer for the actual Info element.
Duration? _mkvDuration(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var offset = 0;
  var end = bytes.length;
  int? readVint({required bool id}) {
    if (offset >= end || bytes[offset] == 0) return null;
    final first = bytes[offset++];
    final width = 9 - first.bitLength;
    if ((id && width > 4) || width - 1 > end - offset) return null;
    var value = id ? first : first & (0xff >> width);
    for (var i = 1; i < width; i++) {
      value = (value << 8) | bytes[offset++];
    }
    return value;
  }

  var inSegment = false;
  var inInfo = false;
  var scaleNs = 1000000;
  double? ticks;
  while (offset < end) {
    final id = readVint(id: true);
    final size = readVint(id: false);
    if (id == null || size == null) return null;
    if (!inSegment && id == 0x18538067) {
      inSegment = true;
      if (size < end - offset) end = offset + size;
      continue;
    }
    if (size > end - offset) return null;
    if (inSegment && !inInfo && id == 0x1549a966) {
      inInfo = true;
      end = offset + size;
      continue;
    }
    if (inInfo && id == 0x2ad7b1 && size > 0 && size <= 8) {
      scaleNs = 0;
      for (var i = 0; i < size; i++) {
        scaleNs = (scaleNs << 8) | bytes[offset + i];
      }
    } else if (inInfo && id == 0x4489) {
      if (size == 4) ticks = data.getFloat32(offset);
      if (size == 8) ticks = data.getFloat64(offset);
    }
    offset += size;
  }
  if (ticks == null || scaleNs <= 0) return null;
  final micros = ticks * scaleNs / 1000;
  if (!micros.isFinite || micros < 1 || micros >= 0x7fffffffffffffff) {
    return null;
  }
  return Duration(microseconds: micros.round());
}
