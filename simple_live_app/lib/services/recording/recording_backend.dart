import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'recording_models.dart';

/// Inspects the on-disk Matroska structure without opening a second player.
class OhosRecordingBackend implements RecordingBackend {
  const OhosRecordingBackend();

  @override
  Future<RecordingMediaInfo> probe(String path) =>
      Isolate.run(() => _readMatroska(path));

  @override
  Future<void> remux(String input, String output,
      {Duration? duration, Duration start = Duration.zero}) async {
    throw UnsupportedError('HarmonyOS MP4 remux is unavailable');
  }

  @override
  Future<void> transcode(String input, String output) async {
    throw UnsupportedError('HarmonyOS MP4 transcoding is unavailable');
  }

  @override
  Future<void> burn(RecordingSession session, String output,
      bool Function() cancelled,
      {void Function(double progress)? onProgress}) async {
    throw UnsupportedError('HarmonyOS danmaku burn-in is unavailable');
  }

  @override
  Future<void> cancel() async {}
}

const _segment = 0x18538067;
const _cluster = 0x1f43b675;

RecordingMediaInfo _readMatroska(String path) {
  final file = File(path).openSync();
  try {
    final reader = _EbmlReader(file);
    final length = file.lengthSync();
    final header = reader.element(0, length);
    if (header.id != 0x1a45dfa3 ||
        !reader.children(header).any((entry) =>
            entry.id == 0x4282 && reader.text(entry) == 'matroska')) {
      throw const FormatException('Missing Matroska header');
    }
    final segment = reader.element(header.end, length);
    if (segment.id != _segment) {
      throw const FormatException('Missing Matroska segment');
    }

    var scale = 1000000;
    double? duration;
    final videoTracks = <int, ({String codec, int width, int height})>{};
    for (final element in reader.children(segment)) {
      if (element.id == 0x1549a966) {
        for (final entry in reader.children(element)) {
          if (entry.id == 0x2ad7b1) scale = reader.unsigned(entry);
          if (entry.id == 0x4489) duration = reader.floating(entry);
        }
      }
      if (element.id == 0x1654ae6b) {
        for (final track in reader.children(element)) {
          if (track.id != 0xae) continue;
          var number = 0, type = 0, width = 0, height = 0;
          var codec = '';
          for (final entry in reader.children(track)) {
            switch (entry.id) {
              case 0xd7:
                number = reader.unsigned(entry);
              case 0x83:
                type = reader.unsigned(entry);
              case 0x86:
                codec = reader.text(entry);
              case 0xe0:
                for (final video in reader.children(entry)) {
                  if (video.id == 0xb0) width = reader.unsigned(video);
                  if (video.id == 0xba) height = reader.unsigned(video);
                }
            }
          }
          if (type == 1 && number > 0 && codec.isNotEmpty &&
              width > 0 && height > 0) {
            videoTracks[number] = (codec: codec, width: width, height: height);
          }
        }
      }
      if (element.id != _cluster || videoTracks.isEmpty) continue;
      for (final entry in reader.children(element)) {
        final blocks = switch (entry.id) {
          0xa3 => [entry], // SimpleBlock
          0xa0 => reader.children(entry).where((child) => child.id == 0xa1),
          _ => const <_EbmlElement>[],
        };
        for (final block in blocks) {
          file.setPositionSync(block.start);
          final trackNumber = reader.vint(block.end);
          final track = videoTracks[trackNumber.value];
          // Track number, two-byte timestamp, flags, then encoded payload.
          if (track == null || block.end - file.positionSync() <= 3) continue;
          final microseconds = (duration ?? 0) * scale / 1000;
          return RecordingMediaInfo(
            duration: microseconds.isFinite && microseconds > 0 &&
                    microseconds < (1 << 53)
                ? Duration(microseconds: microseconds.round())
                : Duration.zero,
            width: track.width,
            height: track.height,
            videoCodec: track.codec,
            hasVideoPackets: true,
          );
        }
      }
    }
    throw const FormatException('Missing complete Matroska video block');
  } finally {
    file.closeSync();
  }
}

typedef _EbmlElement = ({int id, int start, int end});

class _EbmlReader {
  _EbmlReader(this.file);

  final RandomAccessFile file;
  // A valid libmpv capture has track metadata and video near the beginning.
  int _elementsRemaining = 8192;

  Iterable<_EbmlElement> children(_EbmlElement parent) sync* {
    var offset = parent.start;
    while (offset < parent.end) {
      final child = element(offset, parent.end);
      yield child;
      offset = child.end;
    }
  }

  _EbmlElement element(int offset, int limit) {
    if (--_elementsRemaining < 0) {
      throw const FormatException('Matroska probe exceeded element budget');
    }
    file.setPositionSync(offset);
    final id = vint(limit, isId: true).value;
    final size = vint(limit);
    final start = file.positionSync();
    final end = size.unknown && (id == _segment || id == _cluster)
        ? limit
        : start + size.value;
    if (end > limit || (size.unknown && id != _segment && id != _cluster)) {
      throw const FormatException('Truncated or invalid Matroska element');
    }
    return (id: id, start: start, end: end);
  }

  ({int value, bool unknown}) vint(int limit, {bool isId = false}) {
    final first = file.positionSync() < limit ? file.readByteSync() : -1;
    if (first <= 0) throw const FormatException('Invalid EBML integer');
    var marker = 0x80, length = 1;
    while (first & marker == 0) {
      marker >>= 1;
      length++;
    }
    if ((isId && length > 4) || file.positionSync() + length - 1 > limit) {
      throw const FormatException('Truncated EBML integer');
    }
    var value = isId ? first : first ^ marker;
    for (var i = 1; i < length; i++) {
      value = (value << 8) | file.readByteSync();
    }
    return (value: value, unknown: !isId && value == (1 << (7 * length)) - 1);
  }

  Uint8List _bytes(_EbmlElement element, int maximum) {
    final size = element.end - element.start;
    if (size == 0 || size > maximum) {
      throw const FormatException('Invalid Matroska metadata size');
    }
    file.setPositionSync(element.start);
    final bytes = file.readSync(size);
    if (bytes.length != size) throw const FormatException('Truncated metadata');
    return bytes;
  }

  String text(_EbmlElement element) => String.fromCharCodes(_bytes(element, 128));

  int unsigned(_EbmlElement element) =>
      _bytes(element, 7).fold(0, (value, byte) => (value << 8) | byte);

  double floating(_EbmlElement element) {
    final bytes = ByteData.sublistView(_bytes(element, 8));
    return switch (bytes.lengthInBytes) {
      4 => bytes.getFloat32(0),
      8 => bytes.getFloat64(0),
      _ => throw const FormatException('Invalid Matroska duration'),
    };
  }
}
