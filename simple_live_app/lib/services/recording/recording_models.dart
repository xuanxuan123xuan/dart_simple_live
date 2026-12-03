import 'dart:convert';
import 'dart:typed_data';

enum RecordingMode { videoOnly, videoWithDanmaku, burnDanmaku }

/// Runtime state shared by the room coordinator and the HarmonyOS MPV bridge.
/// [RecordingStatus] below is the durable file/export status and intentionally
/// remains separate from this short-lived lifecycle.
enum RecordingLifecycleState {
  idle,
  starting,
  recording,
  stopping,
  failed,
  released,
}

enum RecordingStatus {
  recording,
  interrupted,
  ready,
  queued,
  exporting,
  complete,
  failed
}

/// Durable file stages are independent from the high-level session status.
/// A failed export can retain a usable raw capture for a later retry.
enum RecordingFileState {
  missing,
  partial,
  raw,
  playable,
  exporting,
  exported,
  deleted,
  failed,
}

enum RecordingErrorCode {
  startup,
  native,
  fileSave,
  sessionCleanup,
  timeline,
  unsupported,
  unknown,
}

class RecordingCapabilities {
  const RecordingCapabilities({
    required this.supported,
    required this.reason,
    this.streamRecord = false,
    this.nativeAbi = false,
    this.recordingTimeline = false,
    this.danmakuBurn = false,
    this.code,
  });

  final bool supported;
  final String reason;
  final bool streamRecord;
  final bool nativeAbi;
  final bool recordingTimeline;
  final bool danmakuBurn;
  final String? code;

  factory RecordingCapabilities.fromNative(Map<String, dynamic> values) {
    final nativeAbi = values['nativeRecording'] == true ||
        values['nativeAbi'] == true ||
        values['recordingAbi'] == true;
    final streamRecord = values['streamRecord'] == true;
    final recordingTimeline = values['recordingTimeline'] == true;
    final danmakuBurn = values['danmakuBurn'] == true ||
        values['recordingArguments'] == true;
    final code = values['code']?.toString();
    if (!nativeAbi) {
      return RecordingCapabilities(
        supported: false,
        reason: values['reason']?.toString().trim().isNotEmpty == true
            ? values['reason'].toString()
            : '当前设备不支持录制：鸿蒙 Native 录制组件未提供',
        streamRecord: streamRecord,
        recordingTimeline: recordingTimeline,
        danmakuBurn: danmakuBurn,
        code: code,
      );
    }
    if (!streamRecord) {
      return RecordingCapabilities(
        supported: false,
        reason: values['reason']?.toString().trim().isNotEmpty == true
            ? values['reason'].toString()
            : '当前设备不支持录制：Native 录制未启用',
        nativeAbi: true,
        recordingTimeline: recordingTimeline,
        danmakuBurn: danmakuBurn,
        code: code,
      );
    }
    return RecordingCapabilities(
      supported: true,
      reason: '',
      streamRecord: true,
      nativeAbi: true,
      recordingTimeline: recordingTimeline,
      danmakuBurn: danmakuBurn,
      code: code,
    );
  }
}

class RecordingError {
  const RecordingError({
    required this.code,
    required this.message,
    this.nativeCode,
    this.nativeErrorCode,
    this.cause,
    this.occurredAt,
  });

  final RecordingErrorCode code;
  final String message;
  final int? nativeCode;
  final String? nativeErrorCode;
  final String? cause;
  final DateTime? occurredAt;

  Map<String, dynamic> toJson() => {
        'code': code.name,
        'message': message,
        if (nativeCode != null) 'nativeCode': nativeCode,
        if (nativeErrorCode != null) 'nativeErrorCode': nativeErrorCode,
        if (cause != null) 'cause': cause,
        if (occurredAt != null) 'occurredAt': occurredAt!.toIso8601String(),
      };

  factory RecordingError.fromJson(Map<String, dynamic> json) => RecordingError(
        code: RecordingErrorCode.values.firstWhere(
          (code) => code.name == json['code'],
          orElse: () => RecordingErrorCode.unknown,
        ),
        message: json['message'] as String? ?? '录制失败',
        nativeCode: (json['nativeCode'] as num?)?.toInt(),
        nativeErrorCode: json['nativeErrorCode']?.toString(),
        cause: json['cause'] as String?,
        occurredAt: DateTime.tryParse(json['occurredAt'] as String? ?? ''),
      );
}

typedef RecordingState = RecordingLifecycleState;

/// The source records the already-open player stream; it must not open a URL.
abstract interface class RecordingSource {
  Future<void> start(String path);
  Future<void> stop();

  /// Absolute player media time. Never derive solely from a wall-clock timer.
  Future<Duration> mediaPosition();
  Future<RecordingTimeline?> timeline();
}

/// Releases source-side observers and native operations after [RecordingSource.stop].
/// Implementations must wait for any in-flight timeline or file-finalization work.
abstract interface class RecordingSourceLifetime {
  Future<void> release();
}

class RecordingTimeline {
  const RecordingTimeline(
      {required this.mediaStart,
      required this.confirmed,
      this.fileStart = Duration.zero});
  final Duration mediaStart;
  final bool confirmed;

  /// Absolute timestamp of the first decoded frame retained in the raw file.
  final Duration fileStart;
}

class RecordingStartRequest {
  const RecordingStartRequest(
      {required this.roomId,
      required this.roomTitle,
      required this.platform,
      required this.mode,
      required this.source,
      this.beforeStop});
  final String roomId;
  final String roomTitle;
  final String platform;
  final RecordingMode mode;
  final RecordingSource source;
  final Future<void> Function()? beforeStop;
}

class RecordingSession {
  RecordingSession(
      {required this.id,
      required this.directory,
      required this.roomId,
      required this.roomTitle,
      required this.platform,
      required this.mode,
      required this.createdAt,
      this.status = RecordingStatus.recording,
      this.durationMs = 0,
      this.error,
      this.outputPath,
      this.stopReason,
      this.mediaStartMs,
      this.timelineConfirmed = false,
      this.captureDurationMs,
      this.fileStartMs = 0,
      this.exportBurnDanmaku = false,
      this.captureFailed = false,
      this.exportProgress = 0,
      this.fileState = RecordingFileState.partial,
      this.failure,
      this.phase = RecordingLifecycleState.idle});
  final String id;
  final String directory;
  final String roomId;
  final String roomTitle;
  final String platform;
  final RecordingMode mode;
  final DateTime createdAt;
  RecordingStatus status;
  int durationMs;
  String? error;
  String? outputPath;
  String? stopReason;
  int? mediaStartMs;
  bool timelineConfirmed;
  int? captureDurationMs;
  int fileStartMs;
  bool exportBurnDanmaku;
  bool captureFailed;
  double exportProgress;
  RecordingFileState fileState;
  RecordingError? failure;
  RecordingLifecycleState phase;
  String get rawPath => '$directory/raw.mkv';
  Map<String, dynamic> toJson() => {
        'version': 1,
        'id': id,
        'roomId': roomId,
        'roomTitle': roomTitle,
        'platform': platform,
        'mode': mode.name,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'durationMs': durationMs,
        'error': error,
        'outputPath': outputPath,
        'stopReason': stopReason,
        'mediaStartMs': mediaStartMs,
        'timelineConfirmed': timelineConfirmed,
        'captureDurationMs': captureDurationMs,
        'fileStartMs': fileStartMs,
        'exportBurnDanmaku': exportBurnDanmaku,
        'captureFailed': captureFailed,
        'exportProgress': exportProgress,
        'fileState': fileState.name,
        'phase': phase.name,
        if (failure != null) 'failure': failure!.toJson(),
      };
  factory RecordingSession.fromJson(
          Map<String, dynamic> json, String directory) =>
      RecordingSession(
          id: json['id'] as String,
          directory: directory,
          roomId: json['roomId'] as String,
          roomTitle: json['roomTitle'] as String,
          platform: json['platform'] as String,
          mode: RecordingMode.values.byName(json['mode'] as String),
          createdAt: DateTime.parse(json['createdAt'] as String),
          status: RecordingStatus.values.byName(json['status'] as String),
          durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
          error: json['error'] as String?,
          outputPath: json['outputPath'] as String?,
          stopReason: json['stopReason'] as String?,
          mediaStartMs: (json['mediaStartMs'] as num?)?.toInt(),
          timelineConfirmed: json['timelineConfirmed'] == true,
          captureDurationMs: (json['captureDurationMs'] as num?)?.toInt(),
          fileStartMs: (json['fileStartMs'] as num?)?.toInt() ?? 0,
          exportBurnDanmaku: json['exportBurnDanmaku'] == true,
          captureFailed: json['captureFailed'] == true,
          exportProgress: (json['exportProgress'] as num?)?.toDouble() ?? 0,
          fileState: _fileStateFromJson(json['fileState'] as String?),
          phase: _phaseFromJson(json['phase'] as String?),
          failure: json['failure'] is Map
              ? RecordingError.fromJson(
                  Map<String, dynamic>.from(json['failure'] as Map),
                )
              : null);

  static RecordingFileState _fileStateFromJson(String? value) {
    if (value == null) return RecordingFileState.partial;
    return RecordingFileState.values.firstWhere(
      (state) => state.name == value,
      orElse: () => RecordingFileState.partial,
    );
  }

  static RecordingLifecycleState _phaseFromJson(String? value) {
    return RecordingLifecycleState.values.firstWhere(
      (phase) => phase.name == value,
      orElse: () => RecordingLifecycleState.idle,
    );
  }
}

class RecordingOverlayItem {
  const RecordingOverlayItem(
      {required this.spriteId,
      required this.x,
      required this.y,
      required this.width,
      required this.height,
      this.instanceId,
      this.opacity = 1,
      this.transform,
      this.transformOriginX = 0,
      this.transformOriginY = 0});
  final String spriteId;
  final String? instanceId;
  final double x, y, width, height, opacity;
  final List<double>? transform;
  final double transformOriginX, transformOriginY;
  Map<String, dynamic> toJson() => {
        'spriteId': spriteId,
        if (instanceId != null) 'instanceId': instanceId,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'opacity': opacity,
        'transform': transform,
        'transformOriginX': transformOriginX,
        'transformOriginY': transformOriginY
      };
}

class RecordingOverlayFrame {
  const RecordingOverlayFrame(
      {required this.position,
      required this.canvasWidth,
      required this.canvasHeight,
      required this.items,
      this.videoLeft = 0,
      this.videoTop = 0,
      this.videoWidth,
      this.videoHeight,
      this.opacity = 1});
  final Duration position;
  final double canvasWidth, canvasHeight;
  final double opacity;
  final double videoLeft, videoTop;
  final double? videoWidth, videoHeight;
  final List<RecordingOverlayItem> items;
  Map<String, dynamic> toJson() => {
        'positionMs': position.inMilliseconds,
        'canvasWidth': canvasWidth,
        'canvasHeight': canvasHeight,
        'videoLeft': videoLeft,
        'videoTop': videoTop,
        'videoWidth': videoWidth ?? canvasWidth,
        'videoHeight': videoHeight ?? canvasHeight,
        'opacity': opacity,
        'items': items.map((item) => item.toJson()).toList()
      };
}

class RecordingMediaInfo {
  const RecordingMediaInfo(
      {required this.duration,
      required this.width,
      required this.height,
      required this.videoCodec,
      this.audioCodec,
      this.frameRate = 30,
      this.firstVideoFrameStart,
      this.hasVideoPackets = false});
  final Duration duration;
  final int width, height;
  final String videoCodec;
  final String? audioCodec;
  final double frameRate;

  /// Timestamp of the first decoded video frame relative to the raw file.
  /// Null when the probe could not find a decodable frame promptly.
  final Duration? firstVideoFrameStart;
  /// Structural evidence from a container probe when duration is unknown.
  final bool hasVideoPackets;
  bool get valid =>
      (duration > Duration.zero || hasVideoPackets) && width > 0 && height > 0;
  bool get mp4Compatible =>
      (videoCodec == 'h264' || videoCodec == 'hevc') &&
      (audioCodec == null || audioCodec == 'aac');
}

/// One decoded frame fingerprint paired with its media PTS.
class RecordingFingerprint {
  const RecordingFingerprint(this.position, this.fingerprint);

  final Duration position;
  final String fingerprint;
}

/// Parse the compact metadata emitted by the native fingerprint filter.
List<RecordingFingerprint> parseRecordingFingerprints(String metadata) {
  try {
    final map = jsonDecode(metadata) as Map<String, dynamic>;
    final frames = <RecordingFingerprint>[];
    for (var i = 0; i < 10; i++) {
      final pts = double.tryParse('${map['fp$i.pts']}');
      final hex = map['fp$i.hex'];
      if (pts != null &&
          pts.isFinite &&
          hex is String &&
          RegExp(r'^[0-9a-f]{512}$').hasMatch(hex)) {
        frames.add(RecordingFingerprint(
          Duration(microseconds: (pts * 1000000).round()),
          hex,
        ));
      }
    }
    return frames;
  } on Object {
    return const [];
  }
}

/// Recover the media-to-file offset from independent decoded frames.
RecordingTimeline? matchRecordingTimeline(
  Iterable<RecordingFingerprint> source,
  Iterable<RecordingFingerprint> recorded,
) {
  Map<String, Set<int>> index(Iterable<RecordingFingerprint> frames) {
    final result = <String, Set<int>>{};
    for (final frame in frames) {
      result
          .putIfAbsent(frame.fingerprint, () => <int>{})
          .add(frame.position.inMicroseconds);
    }
    return result;
  }

  final sourceIndex = index(source);
  final recordedIndex = index(recorded);
  final offsets = <int>[];
  for (final entry in recordedIndex.entries) {
    final original = sourceIndex[entry.key];
    if (entry.value.length == 1 && original?.length == 1) {
      offsets.add(original!.single - entry.value.single);
    }
  }
  if (offsets.length < 3) return null;
  offsets.sort();
  final median = offsets[offsets.length ~/ 2];
  if (offsets.any((offset) => (offset - median).abs() > 35000)) return null;
  return RecordingTimeline(
    mediaStart: Duration(microseconds: median),
    confirmed: true,
  );
}

/// Validate an offset and retain the first decoded frame timestamp.
RecordingTimeline? verifyRecordingTimeline(
  Iterable<RecordingFingerprint> source,
  Iterable<RecordingFingerprint> recorded, {
  Duration fileStart = Duration.zero,
  Duration tolerance = const Duration(microseconds: 35000),
}) {
  final matched = matchRecordingTimeline(source, recorded);
  if (matched == null || tolerance < Duration.zero) return null;
  final sourceFrames = source.toList(growable: false);
  final recordedFrames = recorded.toList(growable: false);
  if (sourceFrames.isEmpty || recordedFrames.isEmpty) return null;
  final offset = matched.mediaStart;
  for (final sourceFrame in sourceFrames) {
    for (final recordedFrame in recordedFrames) {
      if (sourceFrame.fingerprint != recordedFrame.fingerprint) continue;
      final error = sourceFrame.position - recordedFrame.position - offset;
      if (error.abs() > tolerance) return null;
    }
  }
  return RecordingTimeline(
    mediaStart: offset + fileStart,
    confirmed: true,
    fileStart: fileStart,
  );
}

abstract interface class RecordingBackend {
  Future<RecordingMediaInfo> probe(String path);
  Future<void> remux(String input, String output,
      {Duration? duration, Duration start = Duration.zero});
  Future<void> transcode(String input, String output);
  Future<void> burn(
      RecordingSession session, String output, bool Function() cancelled,
      {void Function(double progress)? onProgress});

  /// Requests cancellation and waits until the active native operation exits.
  Future<void> cancel();
}

typedef RecordingSpriteBytes = Uint8List;
