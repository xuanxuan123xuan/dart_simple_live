import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'hls_recording_playlist.dart';

enum LiveRecordingEnd { stopped, ended, interrupted, unsupported, storageError }

typedef LiveRecordingResult = ({File? file, LiveRecordingEnd reason});

/// Records one source without changing the player or loading a whole video
/// into memory. Only complete FLV tags or HLS segments are kept on interruption.
class LiveStreamRecording {
  LiveStreamRecording({
    required Uri source,
    required FutureOr<Directory> directory,
    required String roomName,
    Map<String, String> headers = const {},
    required void Function() onStarted,
  })  : _source = source,
        _directory = directory,
        _roomName = roomName,
        _headers = Map.of(headers),
        _onStarted = onStarted {
    _client.connectionTimeout = _networkTimeout;
    completed = _record();
  }

  static const _networkTimeout = Duration(seconds: 15);
  static const _maxManifestSize = 1024 * 1024;
  static const extensions = {'flv', 'ts', 'mp4'};

  final Uri _source;
  final FutureOr<Directory> _directory;
  final String _roomName;
  final Map<String, String> _headers;
  final void Function() _onStarted;
  final _client = HttpClient();
  final _stopSignal = Completer<void>();
  late final Future<LiveRecordingResult> completed;

  late RandomAccessFile _output;
  String? _extension;
  int _written = 0;
  int _committed = 0;

  static bool supportsSource(Uri source) =>
      (source.scheme == 'http' || source.scheme == 'https') &&
      source.host.isNotEmpty;

  Future<LiveRecordingResult> stop() {
    if (!_stopSignal.isCompleted) {
      _stopSignal.complete();
      _client.close(force: true);
    }
    return completed;
  }

  Future<LiveRecordingResult> _record() async {
    File? partial;
    File? saved;
    RandomAccessFile? output;
    var reason = LiveRecordingEnd.ended;
    try {
      final directory = await _directory;
      if (_stopSignal.isCompleted) {
        return (file: null, reason: LiveRecordingEnd.stopped);
      }
      await directory.create(recursive: true);
      final name =
          _roomName.trim().replaceAll(RegExp(r'[\x00-\x1f/\\:*?"<>|]'), '_');
      final title = String.fromCharCodes(name.runes.take(36));
      final now = DateTime.now();
      final timestamp = now.toIso8601String().replaceAll(':', '-');
      final path = '${directory.path}${Platform.pathSeparator}'
          '${timestamp}_${title.isEmpty ? '直播' : title}';
      partial = await File('$path.part').create(exclusive: true);
      output = _output = await partial.open(mode: FileMode.write);

      final (uri, response) = await _request(_source);
      final reader = _RecordingReader(response.timeout(_networkTimeout));
      try {
        final prefix = await reader.read(9);
        if (_matches(prefix, 'FLV')) {
          await _recordFlv(reader, prefix);
        } else if (_matches(prefix, '#EXTM3U')) {
          final manifest = await _readManifest(reader, prefix: prefix);
          await _recordHls(uri, manifest);
        } else {
          throw UnsupportedError('Recording source format');
        }
      } finally {
        await reader.cancel();
      }
    } on FileSystemException {
      reason = LiveRecordingEnd.storageError;
    } on UnsupportedError {
      reason = LiveRecordingEnd.unsupported;
    } on Object {
      reason = LiveRecordingEnd.interrupted;
    } finally {
      _client.close(force: true);
      if (_stopSignal.isCompleted && reason != LiveRecordingEnd.storageError) {
        reason = LiveRecordingEnd.stopped;
      }
      try {
        if (output != null) {
          try {
            if (_committed > 0) {
              await output.truncate(_committed);
              await output.flush();
            }
          } finally {
            await output.close();
          }
        }
        if (partial != null && _committed > 0) {
          final path = partial.path;
          saved = await partial.rename(
            '${path.substring(0, path.length - '.part'.length)}.$_extension',
          );
        }
      } on FileSystemException {
        reason = LiveRecordingEnd.storageError;
      }
      // A failed flush/rename can leave useful data on disk for recovery.
      if (partial != null && _committed == 0) {
        try {
          await partial.delete();
        } on FileSystemException {
          reason = LiveRecordingEnd.storageError;
        }
      }
    }
    return (file: saved, reason: reason);
  }

  Future<void> _recordFlv(_RecordingReader reader, Uint8List prefix) async {
    _extension = 'flv';
    if (prefix.length != 9 || prefix[3] != 1) {
      throw const FormatException('Invalid FLV header');
    }
    final headerSize = ByteData.sublistView(prefix).getUint32(5);
    if (headerSize < 9 || headerSize > 64 * 1024) {
      throw const FormatException('Invalid FLV header size');
    }
    await _write(prefix);
    await _copy(reader, length: headerSize - prefix.length + 4);

    while (!_stopSignal.isCompleted) {
      final header = await reader.read(11);
      if (header.isEmpty) return;
      if (header.length != 11) throw const FormatException('Partial FLV tag');
      final dataSize = (header[1] << 16) | (header[2] << 8) | header[3];
      await _write(header);
      await _copy(reader, length: dataSize);
      final trailer = await reader.read(4);
      if (trailer.length != 4 ||
          ByteData.sublistView(trailer).getUint32(0) != 11 + dataSize) {
        throw const FormatException('Invalid FLV tag size');
      }
      await _write(trailer);
      final type = header[0] & 0x1f;
      if (_committed > 0 || (dataSize > 0 && (type == 8 || type == 9))) {
        _commit();
      }
    }
  }

  Future<void> _recordHls(Uri uri, String manifest) async {
    var playlist = HlsRecordingPlaylist.parse(uri, manifest);
    for (var depth = 0; playlist.variant != null; depth++) {
      if (depth == 4) throw const FormatException('Nested HLS master playlist');
      (uri, playlist) = await _fetchPlaylist(playlist.variant!);
    }
    HlsRecordingSegment? last;
    final stalled = Stopwatch()..start();
    while (!_stopSignal.isCompleted) {
      final segments = playlist.segments;
      // Begin near the live edge. After that, write every new full segment.
      final start = last == null && !playlist.ended && segments.isNotEmpty
          ? segments.length - 1
          : 0;
      for (final segment in segments.skip(start)) {
        if (_stopSignal.isCompleted) return;
        if (last != null && segment.sequence <= last.sequence) continue;
        if (segment.unsupported) throw UnsupportedError('HLS segment format');
        if (last != null &&
            (segment.sequence != last.sequence + 1 ||
                segment.discontinuity != last.discontinuity ||
                segment.initialization != last.initialization)) {
          throw const FormatException('HLS recording continuity changed');
        }
        final initialization = segment.initialization;
        _extension ??= initialization == null ? 'ts' : 'mp4';
        if (last == null && initialization != null) {
          await _copyHlsPart(initialization, initialization: true);
        }
        await _copyHlsPart(segment.uri);
        _commit();
        last = segment;
        stalled.reset();
      }
      if (playlist.ended) return;
      if (stalled.elapsed > playlist.targetDuration * 3 + _networkTimeout) {
        throw const FormatException('HLS playlist stopped advancing');
      }
      await _stopSignal.future.timeout(
        playlist.targetDuration ~/ 2,
        onTimeout: () {},
      );
      if (_stopSignal.isCompleted) return;
      (uri, playlist) = await _fetchPlaylist(uri);
      if (playlist.variant != null) {
        throw const FormatException('HLS media playlist changed');
      }
    }
  }

  Future<(Uri, HlsRecordingPlaylist)> _fetchPlaylist(Uri source) async {
    final (uri, response) = await _request(source);
    final reader = _RecordingReader(response.timeout(_networkTimeout));
    try {
      return (
        uri,
        HlsRecordingPlaylist.parse(uri, await _readManifest(reader))
      );
    } finally {
      await reader.cancel();
    }
  }

  Future<String> _readManifest(_RecordingReader reader,
      {List<int> prefix = const []}) async {
    final bytes = BytesBuilder(copy: false)..add(prefix);
    while (true) {
      final chunk = await reader.nextChunk(64 * 1024);
      if (chunk.isEmpty) return utf8.decode(bytes.takeBytes());
      if (bytes.length + chunk.length > _maxManifestSize) {
        throw const FormatException('HLS playlist too large');
      }
      bytes.add(chunk);
    }
  }

  Future<void> _copyHlsPart(Uri source, {bool initialization = false}) async {
    final (_, response) = await _request(source);
    final reader = _RecordingReader(response.timeout(_networkTimeout));
    try {
      final before = _written;
      if (_extension == 'ts') {
        final prefix = await reader.read(188);
        if (prefix.length != 188 || prefix.first != 0x47) {
          throw UnsupportedError('HLS segment is not MPEG-TS');
        }
        await _write(prefix);
        await _copy(reader);
      } else {
        await _copyMp4Part(reader, initialization: initialization);
      }
      final length = _written - before;
      if ((response.compressionState ==
                  HttpClientResponseCompressionState.notCompressed &&
              response.contentLength >= 0 &&
              length != response.contentLength) ||
          (_extension == 'ts' && length % 188 != 0)) {
        throw const FormatException('Incomplete HLS segment');
      }
    } finally {
      await reader.cancel();
    }
  }

  Future<void> _copyMp4Part(_RecordingReader reader,
      {required bool initialization}) async {
    final requiredBoxes = initialization ? {'moov'} : {'moof', 'mdat'};
    while (true) {
      final header = await reader.read(8);
      if (header.isEmpty) break;
      if (header.length != 8) throw const FormatException('Partial MP4 box');
      final type = String.fromCharCodes(header.skip(4));
      var size = ByteData.sublistView(header).getUint32(0);
      var headerSize = 8;
      await _write(header);
      if (size == 1) {
        final extendedSize = await reader.read(8);
        if (extendedSize.length != 8) {
          throw const FormatException('Partial MP4 box size');
        }
        size = ByteData.sublistView(extendedSize).getUint64(0);
        headerSize += 8;
        await _write(extendedSize);
      }
      // A box extending to EOF cannot be concatenated with later fragments.
      if (size < headerSize) throw UnsupportedError('Unbounded MP4 box');
      await _copy(reader, length: size - headerSize);
      requiredBoxes.remove(type);
    }
    if (requiredBoxes.isNotEmpty) throw UnsupportedError('HLS MP4 segment');
  }

  Future<(Uri, HttpClientResponse)> _request(Uri uri) async {
    for (var redirects = 0; redirects <= 5; redirects++) {
      if (_stopSignal.isCompleted) throw const HttpException('Recording ended');
      if (!supportsSource(uri)) throw UnsupportedError('Recording URL scheme');
      final request = await _client.getUrl(uri).timeout(_networkTimeout);
      request.followRedirects = false;
      final sameOrigin = uri.origin == _source.origin;
      for (final header in _headers.entries) {
        final name = header.key.toLowerCase();
        if (name == 'host' || name == 'range' || name == 'content-length') {
          continue;
        }
        if (sameOrigin ||
            name == 'user-agent' ||
            name == 'referer' ||
            name == 'origin') {
          request.headers.set(header.key, header.value);
        }
      }
      final response = await request.close().timeout(_networkTimeout);
      if (response.statusCode == HttpStatus.ok) return (uri, response);
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (!response.isRedirect || location == null) {
        throw HttpException('Recording HTTP ${response.statusCode}');
      }
      await response.drain<void>().timeout(_networkTimeout);
      uri = uri.resolve(location);
    }
    throw const HttpException('Too many recording redirects');
  }

  Future<void> _copy(_RecordingReader reader, {int? length}) async {
    var remaining = length;
    while (remaining == null || remaining > 0) {
      if (_stopSignal.isCompleted) throw const HttpException('Recording ended');
      final chunk = await reader.nextChunk(
        remaining != null && remaining < 64 * 1024 ? remaining : 64 * 1024,
      );
      if (chunk.isEmpty) {
        if (remaining != null) throw const FormatException('Incomplete media');
        return;
      }
      await _write(chunk);
      if (remaining != null) remaining -= chunk.length;
    }
  }

  static bool _matches(List<int> bytes, String magic) {
    if (bytes.length < magic.length) return false;
    for (var index = 0; index < magic.length; index++) {
      if (bytes[index] != magic.codeUnitAt(index)) return false;
    }
    return true;
  }

  Future<void> _write(List<int> bytes) async {
    await _output.writeFrom(bytes);
    _written += bytes.length;
  }

  void _commit() {
    final first = _committed == 0;
    _committed = _written;
    if (first) _onStarted();
  }
}

class _RecordingReader {
  _RecordingReader(Stream<List<int>> stream)
      : _iterator = StreamIterator(stream);

  final StreamIterator<List<int>> _iterator;
  List<int> _chunk = const [];
  int _offset = 0;

  Future<List<int>> nextChunk(int limit) async {
    while (_offset == _chunk.length) {
      if (!await _iterator.moveNext()) return const [];
      _chunk = _iterator.current;
      _offset = 0;
    }
    final end = (_offset + limit).clamp(0, _chunk.length);
    final chunk = _chunk;
    final start = _offset;
    _offset = end;
    return chunk is Uint8List
        ? Uint8List.sublistView(chunk, start, end)
        : chunk.sublist(start, end);
  }

  Future<Uint8List> read(int length) async {
    final bytes = BytesBuilder(copy: false);
    while (bytes.length < length) {
      final chunk = await nextChunk(length - bytes.length);
      if (chunk.isEmpty) break;
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  Future<void> cancel() => _iterator.cancel();
}
