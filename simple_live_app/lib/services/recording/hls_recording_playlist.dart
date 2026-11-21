import 'dart:convert';

class HlsRecordingPlaylist {
  const HlsRecordingPlaylist({
    required this.segments,
    required this.targetDuration,
    required this.ended,
    this.variant,
  });

  final List<HlsRecordingSegment> segments;
  final Duration targetDuration;
  final bool ended;
  final Uri? variant;

  static HlsRecordingPlaylist parse(Uri base, String manifest) {
    final lines = const LineSplitter().convert(manifest);
    if (lines.isEmpty || lines.first.trim() != '#EXTM3U') {
      throw const FormatException('Invalid HLS playlist');
    }

    final segments = <HlsRecordingSegment>[];
    final variants = <({Uri uri, int bandwidth, String? audioGroup})>[];
    final embeddedAudioGroups = <String>{};
    var isMaster = false;
    var sequence = 0;
    var discontinuity = 0;
    var targetSeconds = 0;
    var ended = false;
    var encrypted = false;
    var segmentPending = false;
    var hasByteRange = false;
    var hasGap = false;
    var unsupportedInitialization = false;
    Uri? initialization;
    ({int bandwidth, String? audioGroup})? variant;
    for (final rawLine in lines.skip(1)) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (!line.startsWith('#')) {
        final uri = base.resolve(line);
        final stream = variant;
        if (stream != null) {
          variants.add((
            uri: uri,
            bandwidth: stream.bandwidth,
            audioGroup: stream.audioGroup
          ));
        }
        if (segmentPending) {
          segments.add(HlsRecordingSegment(
            uri: uri,
            sequence: sequence++,
            discontinuity: discontinuity,
            initialization: initialization,
            unsupported: encrypted ||
                hasByteRange ||
                unsupportedInitialization ||
                hasGap,
          ));
        }
        variant = null;
        segmentPending = hasByteRange = hasGap = false;
        continue;
      }
      final separator = line.indexOf(':');
      final tag = separator == -1 ? line : line.substring(0, separator);
      final value = separator == -1 ? '' : line.substring(separator + 1);
      switch (tag) {
        case '#EXT-X-STREAM-INF':
          isMaster = true;
          final attributes = _attributes(value);
          variant = (
            bandwidth: int.tryParse(attributes['BANDWIDTH'] ?? '') ?? 0,
            audioGroup: attributes['AUDIO'],
          );
        case '#EXT-X-MEDIA':
          final attributes = _attributes(value);
          final group = attributes['GROUP-ID'];
          if (attributes['TYPE'] == 'AUDIO' &&
              group != null &&
              !attributes.containsKey('URI')) {
            embeddedAudioGroups.add(group);
          }
        case '#EXT-X-MEDIA-SEQUENCE':
          sequence = int.tryParse(value) ?? 0;
        case '#EXT-X-DISCONTINUITY-SEQUENCE':
          discontinuity = int.tryParse(value) ?? 0;
        case '#EXT-X-TARGETDURATION':
          targetSeconds = int.tryParse(value) ?? 0;
        case '#EXT-X-DISCONTINUITY':
          discontinuity++;
        case '#EXT-X-KEY':
          encrypted = _attributes(value)['METHOD'] != 'NONE';
        case '#EXT-X-MAP':
          final attributes = _attributes(value);
          final uri = attributes['URI'];
          if (uri == null) throw const FormatException('Invalid HLS map');
          initialization = base.resolve(uri);
          unsupportedInitialization =
              encrypted || attributes.containsKey('BYTERANGE');
        case '#EXT-X-BYTERANGE':
          hasByteRange = true;
        case '#EXT-X-GAP':
          hasGap = true;
        case '#EXT-X-SKIP':
          // Without the previous playlist this delta has no full sequence map.
          throw UnsupportedError('HLS delta playlist');
        case '#EXTINF':
          segmentPending = true;
        case '#EXT-X-ENDLIST':
          ended = true;
      }
    }
    Uri? bestVariant;
    var bestBandwidth = -1;
    for (final stream in variants) {
      if (stream.audioGroup != null &&
          !embeddedAudioGroups.contains(stream.audioGroup)) {
        continue;
      }
      if (stream.bandwidth > bestBandwidth) {
        bestVariant = stream.uri;
        bestBandwidth = stream.bandwidth;
      }
    }
    if (isMaster && bestVariant == null) {
      throw UnsupportedError('HLS variant requires alternate audio');
    }
    if (!isMaster && targetSeconds <= 0) {
      throw const FormatException('Missing HLS target duration');
    }
    return HlsRecordingPlaylist(
      segments: segments,
      targetDuration: Duration(seconds: targetSeconds),
      ended: ended,
      variant: bestVariant,
    );
  }

  static Map<String, String> _attributes(String value) {
    return {
      for (final match in RegExp(r'(?:^|,)([A-Z0-9-]+)=(?:"([^"]*)"|([^,]*))')
          .allMatches(value))
        match[1]!: match[2] ?? match[3]!,
    };
  }
}

class HlsRecordingSegment {
  const HlsRecordingSegment({
    required this.uri,
    required this.sequence,
    required this.discontinuity,
    required this.initialization,
    required this.unsupported,
  });

  final Uri uri;
  final int sequence;
  final int discontinuity;
  final Uri? initialization;
  final bool unsupported;
}
