import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_playback_profile_policy.dart';
import 'package:simple_live_app/services/ohos_playback_capabilities_service.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_ohos/video_player_ohos.dart' as ohos_plugin;

enum OhosPlaybackHealthIssue {
  bufferingTimeout,
  playbackStall,

  /// Neither the timeline nor the native heartbeat has ever been observed, so
  /// liveness cannot be judged. Reported for diagnostics only: the picture may
  /// well be fine, and retrying would interrupt a stream that is playing.
  playbackUnobservable,
}

typedef OhosVideoValueChanged = void Function(
  int playerGeneration,
  VideoPlayerValue value,
);

/// Native playback telemetry for one player generation.
typedef OhosVideoTelemetryChanged = void Function(
  int playerGeneration,
  OhosPlaybackTelemetry telemetry,
);

typedef OhosPlaybackProfileChanged = void Function(
  int sessionGeneration,
  int playerGeneration,
  OhosPlaybackProfileDecision decision,
);

/// Liveness and cache evidence gathered from the native AVPlayer.
@immutable
class OhosPlaybackTelemetry {
  const OhosPlaybackTelemetry({
    this.heartbeatAt,
    this.position,
    this.cacheDuration,
    this.cacheSampledAt,
    this.hasCacheUpdate = false,
  });

  /// When the most recent native clock tick arrived, or null when this
  /// generation has never produced one.
  ///
  /// Only `TIME_UPDATE` sets this. Cache telemetry deliberately leaves it
  /// untouched, because a buffer that no longer drains keeps reporting depth
  /// long after the clock has died — treating that as a heartbeat would
  /// disguise a dead player as a healthy one.
  final DateTime? heartbeatAt;

  /// Timeline reported alongside the heartbeat, when AVPlayer exposes one.
  final Duration? position;

  /// Depth of the native read-ahead cache, when reported.
  final Duration? cacheDuration;

  /// When the cache depth above was sampled, when the backend reports it.
  /// Kept separate from [heartbeatAt] so a stale buffer cannot masquerade as
  /// a live clock tick.
  final DateTime? cacheSampledAt;

  /// Whether this telemetry carries a fresh cache-depth sample rather than
  /// only liveness evidence.
  final bool hasCacheUpdate;
}

const ohosBufferingTimeout = Duration(seconds: 8);
const ohosPlaybackStallTimeout = Duration(seconds: 12);
const ohosFirstFrameTimeout = Duration(seconds: 12);

/// A heartbeat fires about once per second, so this tolerates a long gap
/// before concluding the native player has gone quiet.
const ohosHeartbeatStallTimeout = Duration(seconds: 10);

/// Grace period before declaring liveness unobservable, giving both the
/// timeline and the heartbeat a fair chance to show up first.
const ohosUnobservableGrace = Duration(seconds: 20);

/// Classifies playback health from the strongest evidence available.
///
/// Evidence is layered, strongest first:
///  1. the timeline advances — unambiguously healthy;
///  2. the timeline is frozen but native heartbeats keep arriving — alive with
///     no exposed timeline, which is normal for HTTP-FLV live on HarmonyOS;
///  3. neither signal has ever appeared — unjudgeable, never a retry trigger.
///
/// Buffering keeps its own independent timer, since a player can be stuck
/// buffering while its clock still ticks.
@visibleForTesting
OhosPlaybackHealthIssue? detectOhosPlaybackHealthIssue({
  required VideoPlayerValue value,
  required DateTime now,
  required DateTime? bufferingSince,
  required DateTime lastProgressAt,
  required bool hasObservedProgress,
  DateTime? lastHeartbeatAt,
  bool hasObservedHeartbeat = false,
  DateTime? monitoringSince,
}) {
  final bool liveClockStalled = hasObservedProgress
      ? now.difference(lastProgressAt) >= ohosPlaybackStallTimeout
      : hasObservedHeartbeat &&
          lastHeartbeatAt != null &&
          now.difference(lastHeartbeatAt) >= ohosHeartbeatStallTimeout;

  if (value.isBuffering) {
    if (bufferingSince != null &&
        (now.difference(bufferingSince) >= ohosBufferingTimeout ||
            liveClockStalled)) {
      return OhosPlaybackHealthIssue.bufferingTimeout;
    }
    return null;
  }

  if (!value.isPlaying) {
    return null;
  }

  if (liveClockStalled) {
    return OhosPlaybackHealthIssue.playbackStall;
  }

  // No timeline and no heartbeat ever seen. Report it so the cause is visible
  // in logs instead of silently disabling every progress-based safeguard.
  if (!hasObservedProgress &&
      !hasObservedHeartbeat &&
      monitoringSince != null &&
      now.difference(monitoringSince) >= ohosUnobservableGrace) {
    return OhosPlaybackHealthIssue.playbackUnobservable;
  }

  return null;
}

bool didOhosPlaybackTimelineProgress({
  required Duration current,
  required Duration previous,
}) {
  if (current > previous) {
    return true;
  }
  // A live HLS window can restart its timestamp after a discontinuity. Count
  // a meaningful rewind as progress so the watchdog does not wait for the new
  // timeline to catch up to the old timestamp.
  return previous - current >= const Duration(seconds: 2);
}

/// Checks whether the current stream moved during the foreground probe.
bool shouldReconnectOhosAfterForeground({
  required VideoPlayerValue value,
  required Duration previousPosition,
  required DateTime? previousHeartbeat,
  required DateTime? currentHeartbeat,
}) {
  if (value.hasError || !value.isInitialized || !value.isPlaying) return true;
  if (didOhosPlaybackTimelineProgress(
    current: value.position,
    previous: previousPosition,
  )) {
    return false;
  }
  if (value.isBuffering || previousPosition > Duration.zero) return true;
  return previousHeartbeat != null &&
      (currentHeartbeat == null || !currentHeartbeat.isAfter(previousHeartbeat));
}

@visibleForTesting
bool looksLikeOhosPlaybackCompleted({
  required VideoPlayerValue current,
  required VideoPlayerValue? previous,
}) {
  if (previous == null ||
      !current.isInitialized ||
      current.hasError ||
      current.isBuffering) {
    return false;
  }

  final duration = current.duration;
  final stoppedAtEnd = previous.isPlaying &&
      !current.isPlaying &&
      duration > Duration.zero &&
      current.position >= duration - const Duration(seconds: 1);

  // Do not treat a rewind to zero as completion for a live stream. HLS live
  // windows can reset their timeline during a discontinuity, which used to
  // trigger the retry limit and incorrectly mark an active room as offline.
  return stoppedAtEnd;
}

/// HarmonyOS native AVPlayer texture surface (HLS and HTTP-FLV).
class OhosVideoPlayer extends StatefulWidget {
  const OhosVideoPlayer({
    super.key,
    required this.url,
    required this.revision,
    this.headers,
    this.onError,
    this.onControllerReady,
    this.onControllerDisposed,
    this.onValueChanged,
    this.onGenerationValueChanged,
    this.onTelemetry,
    this.onFirstFrame,
    this.onPlaybackProfileChanged,
    this.onCompleted,
    this.fit = BoxFit.contain,
    this.forcedAspectRatio,
    required this.initialVolume,
    required this.sessionGeneration,
    required this.requestedPlaybackProfile,
  });

  final String url;
  final int revision;
  final Map<String, String>? headers;
  final ValueChanged<String>? onError;
  final ValueChanged<VideoPlayerController>? onControllerReady;
  final ValueChanged<VideoPlayerController>? onControllerDisposed;
  final ValueChanged<VideoPlayerValue>? onValueChanged;
  final OhosVideoValueChanged? onGenerationValueChanged;
  final OhosVideoTelemetryChanged? onTelemetry;
  final ValueChanged<int>? onFirstFrame;
  final OhosPlaybackProfileChanged? onPlaybackProfileChanged;
  final VoidCallback? onCompleted;
  final BoxFit fit;
  final double? forcedAspectRatio;

  /// Current session volume on the native 0..1 scale.
  ///
  /// The owning controller keeps the persisted user intent on a 0..100 scale;
  /// every native controller reconstruction must receive its current value.
  final double initialVolume;

  /// Room-level generation. Unlike [revision], this remains unchanged while
  /// the current room rebuilds its player or switches CDN lines.
  final int sessionGeneration;

  /// Persisted app setting (`stable` or `lowLatencyExperimental`).
  final String requestedPlaybackProfile;

  @override
  State<OhosVideoPlayer> createState() => _OhosVideoPlayerState();
}

class _OhosVideoPlayerState extends State<OhosVideoPlayer> {
  static const _initializationTimeout = Duration(seconds: 15);
  static const _watchdogInterval = Duration(seconds: 1);

  // One live-room AVPlayer at a time, including when a switch replaces
  // the whole widget before the previous controller has finished disposing.
  static Future<void>? _pendingControllerRelease;

  VideoPlayerController? _controller;
  int? _controllerGeneration;
  VoidCallback? _controllerListener;
  int _initializationGeneration = 0;
  bool _ready = false;
  bool _errorReported = false;
  String? _error;
  Timer? _watchdogTimer;
  Timer? _firstFrameTimer;
  StreamSubscription<ohos_plugin.OhosFirstFrameEvent>? _firstFrameSubscription;
  StreamSubscription<ohos_plugin.OhosPlaybackTelemetryEvent>?
      _telemetrySubscription;
  StreamSubscription<ohos_plugin.OhosPlaybackProfileEvent>?
      _profileSubscription;
  DateTime? _bufferingSince;
  DateTime _lastProgressAt = DateTime.now();
  Duration _lastPosition = Duration.zero;
  bool _hasObservedProgress = false;
  DateTime? _lastHeartbeatAt;
  bool _hasObservedHeartbeat = false;
  Duration? _lastCacheDuration;
  DateTime? _monitoringSince;
  bool _unobservableReported = false;
  bool _completionReported = false;
  bool _firstFrameRendered = false;
  VideoPlayerValue? _previousValue;
  int? _lowLatencyDisabledSessionGeneration;
  bool _profileFallbackInProgress = false;
  OhosPlaybackProfileDecision _activePlaybackProfileDecision =
      const OhosPlaybackProfileDecision(
    profile: ohos_plugin.OhosPlaybackProfile.stable,
    reason: OhosPlaybackProfileDecisionReason.stableRequested,
  );

  @override
  void initState() {
    super.initState();
    _firstFrameSubscription =
        ohos_plugin.OhosVideoPlayer.firstFrameEvents.listen((event) {
      _handleNativeFirstFrame(event);
    });
    _telemetrySubscription =
        ohos_plugin.OhosVideoPlayer.playbackTelemetryEvents.listen((event) {
      _handleNativeTelemetry(event);
    });
    _profileSubscription =
        ohos_plugin.OhosVideoPlayer.playbackProfileEvents.listen((event) {
      _handleNativePlaybackProfile(event);
    });
    _initialize();
  }

  @override
  void didUpdateWidget(covariant OhosVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionGeneration != widget.sessionGeneration) {
      _lowLatencyDisabledSessionGeneration = null;
      _profileFallbackInProgress = false;
    }
    if (oldWidget.revision != widget.revision ||
        oldWidget.url != widget.url ||
        !mapEquals(oldWidget.headers, widget.headers) ||
        oldWidget.sessionGeneration != widget.sessionGeneration ||
        oldWidget.requestedPlaybackProfile != widget.requestedPlaybackProfile) {
      _initialize();
    }
  }

  Future<void> _initialize() async {
    final generation = ++_initializationGeneration;
    final profileDecision = await _resolvePlaybackProfileDecision();
    if (!mounted || generation != _initializationGeneration) {
      return;
    }
    // On HarmonyOS tablets a landscape route can be inserted before the
    // Flutter view has completed its first layout pass. Creating the shared
    // native texture in that window races the surface-size handoff and can
    // leave the first room blank until the user rotates to portrait. Let the
    // route publish one frame so Flutter and the native surface agree on the
    // initial orientation before the player is created.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || generation != _initializationGeneration) {
      return;
    }
    _activePlaybackProfileDecision = profileDecision;
    _profileFallbackInProgress = false;
    widget.onPlaybackProfileChanged?.call(
      widget.sessionGeneration,
      widget.revision,
      profileDecision,
    );
    _releaseController();
    _ready = false;
    _errorReported = false;
    _error = null;
    _resetPlaybackHealth();
    if (mounted) {
      setState(() {});
    }

    await _pendingControllerRelease;
    if (!mounted || generation != _initializationGeneration) {
      return;
    }

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      httpHeaders: widget.headers ?? const <String, String>{},
      videoPlayerOptions: VideoPlayerOptions(
        mixWithOthers: false,
        allowBackgroundPlayback: true,
      ),
    );
    _controller = controller;
    _controllerGeneration = generation;
    _controllerListener = () => _handleValueChanged(controller);
    controller.addListener(_controllerListener!);
    widget.onControllerReady?.call(controller);
    try {
      ohos_plugin.OhosVideoPlayer.configureNextCreation(
        profile: profileDecision.profile,
        generation: widget.revision,
      );
      await controller.initialize().timeout(_initializationTimeout);
      if (!_isCurrent(generation, controller)) {
        return;
      }
      await controller.setVolume(widget.initialVolume.clamp(0.0, 1.0));
      if (!_isCurrent(generation, controller)) return;
      await controller.play().timeout(_initializationTimeout);
      if (_isCurrent(generation, controller)) {
        setState(() => _ready = true);
        _startFirstFrameTimeout(generation, controller);
        _startWatchdog();
      }
      _handleValueChanged(controller);
    } catch (e) {
      if (!_isCurrent(generation, controller)) {
        return;
      }
      // 初始化超时/失败后 AVPlayer 可能仍挂在 native 侧：必须像开头释放旧
      // controller 一样把它 detach 并 dispose，避免悬挂的原生播放器泄漏。
      _releaseController();
      _reportError(
        e is TimeoutException ? '播放器初始化超时，请检查网络或切换线路' : e.toString(),
      );
    }
  }

  Future<OhosPlaybackProfileDecision> _resolvePlaybackProfileDecision() async {
    final disabledForSession =
        _lowLatencyDisabledSessionGeneration == widget.sessionGeneration;
    var supported = false;
    if (!disabledForSession &&
        widget.requestedPlaybackProfile ==
            ohosLowLatencyExperimentalProfileValue) {
      supported =
          (await OhosPlaybackCapabilitiesService.instance.getCapabilities())
              .lowLatencyExperimentalSupported;
    }
    return resolveOhosPlaybackProfile(
      requestedProfile: widget.requestedPlaybackProfile,
      source: widget.url,
      lowLatencyExperimentalSupported: supported,
      disabledForSession: disabledForSession,
    );
  }

  bool _isCurrent(int? generation, VideoPlayerController controller) {
    return mounted &&
        generation == _initializationGeneration &&
        identical(_controller, controller);
  }

  void _handleValueChanged(VideoPlayerController controller) {
    if (!_isCurrent(_controllerGeneration, controller)) {
      return;
    }
    final value = controller.value;
    widget.onValueChanged?.call(value);
    widget.onGenerationValueChanged?.call(widget.revision, value);
    if (looksLikeOhosPlaybackCompleted(
          current: value,
          previous: _previousValue,
        ) &&
        !_completionReported) {
      _completionReported = true;
      widget.onCompleted?.call();
    }
    _previousValue = value;
    if (value.hasError) {
      _reportError(value.errorDescription ?? '播放器发生未知错误');
    }
  }

  void _resetPlaybackHealth() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _firstFrameTimer?.cancel();
    _firstFrameTimer = null;
    _bufferingSince = null;
    _lastProgressAt = DateTime.now();
    _lastPosition = Duration.zero;
    _hasObservedProgress = false;
    // A new source owns a fresh clock; stale liveness would mask one that
    // never starts.
    _lastHeartbeatAt = null;
    _hasObservedHeartbeat = false;
    _lastCacheDuration = null;
    _monitoringSince = null;
    _unobservableReported = false;
    _completionReported = false;
    _firstFrameRendered = false;
    _previousValue = null;
  }

  void _handleNativeTelemetry(
    ohos_plugin.OhosPlaybackTelemetryEvent event,
  ) {
    final controller = _controller;
    if (controller == null || !_isCurrent(_controllerGeneration, controller)) {
      return;
    }
    // This app pins a video_player fork whose texture id is the only stable
    // key shared with the native per-texture EventChannel.
    // ignore: invalid_use_of_visible_for_testing_member
    if (event.textureId != controller.textureId) {
      return;
    }

    final now = DateTime.now();
    if (event.cacheDuration != null) {
      _lastCacheDuration = event.cacheDuration;
    }
    // Only the clock tick proves the native player is alive. Cache telemetry
    // can keep arriving from a buffer that no longer drains.
    if (event.kind == ohos_plugin.OhosPlaybackTelemetryKind.playbackTime) {
      _lastHeartbeatAt = now;
      _hasObservedHeartbeat = true;
    }

    widget.onTelemetry?.call(
      widget.revision,
      OhosPlaybackTelemetry(
        heartbeatAt: _lastHeartbeatAt,
        position: event.position,
        cacheDuration: _lastCacheDuration,
      ),
    );
  }

  void _handleNativeFirstFrame(ohos_plugin.OhosFirstFrameEvent event) {
    final controller = _controller;
    if (controller == null ||
        !_isCurrent(_controllerGeneration, controller) ||
        _firstFrameRendered) {
      return;
    }
    // This app pins a video_player fork whose texture id is the only stable
    // key shared with the native per-texture EventChannel.
    // ignore: invalid_use_of_visible_for_testing_member
    final currentTextureId = controller.textureId;
    if (event.textureId != currentTextureId) {
      return;
    }
    _firstFrameRendered = true;
    _firstFrameTimer?.cancel();
    _firstFrameTimer = null;
    widget.onFirstFrame?.call(widget.revision);
  }

  void _startFirstFrameTimeout(
    int generation,
    VideoPlayerController controller,
  ) {
    _firstFrameTimer?.cancel();
    if (_firstFrameRendered) {
      return;
    }
    _firstFrameTimer = Timer(ohosFirstFrameTimeout, () {
      if (_isCurrent(generation, controller) && !_firstFrameRendered) {
        _reportError(
          '首帧渲染超过 ${ohosFirstFrameTimeout.inSeconds} 秒，正在重试',
        );
      }
    });
  }

  void _startWatchdog() {
    _watchdogTimer?.cancel();
    _monitoringSince = DateTime.now();
    _watchdogTimer = Timer.periodic(
      _watchdogInterval,
      (_) => _checkPlaybackHealth(),
    );
  }

  void _checkPlaybackHealth() {
    final controller = _controller;
    if (!_ready ||
        controller == null ||
        !_isCurrent(_controllerGeneration, controller) ||
        !controller.value.isInitialized ||
        controller.value.hasError ||
        _completionReported ||
        _errorReported) {
      return;
    }

    final value = controller.value;
    final now = DateTime.now();

    if (value.isBuffering) {
      _bufferingSince ??= now;
    } else {
      _bufferingSince = null;

      // Paused time must not count toward a later playback stall.
      if (!value.isPlaying) {
        _lastPosition = value.position;
        _lastProgressAt = now;
        return;
      }

      if (didOhosPlaybackTimelineProgress(
        current: value.position,
        previous: _lastPosition,
      )) {
        _hasObservedProgress = true;
        _lastPosition = value.position;
        _lastProgressAt = now;
        return;
      }
    }

    switch (detectOhosPlaybackHealthIssue(
      value: value,
      now: now,
      bufferingSince: _bufferingSince,
      lastProgressAt: _lastProgressAt,
      hasObservedProgress: _hasObservedProgress,
      lastHeartbeatAt: _lastHeartbeatAt,
      hasObservedHeartbeat: _hasObservedHeartbeat,
      monitoringSince: _monitoringSince,
    )) {
      case OhosPlaybackHealthIssue.bufferingTimeout:
        _reportError('播放器持续缓冲超过 ${ohosBufferingTimeout.inSeconds} 秒，正在重试');
      case OhosPlaybackHealthIssue.playbackStall:
        _reportError('播放进度停止超过 ${ohosPlaybackStallTimeout.inSeconds} 秒，正在重试');
      case OhosPlaybackHealthIssue.playbackUnobservable:
        // Deliberately not an error: the stream is very likely playing, and a
        // retry here would interrupt a working picture for no reason.
        if (!_unobservableReported) {
          _unobservableReported = true;
          Log.d('[ohos-player] 无法获取播放进度与心跳，已停用进度看门狗，'
              '仅保留缓冲超时保护');
        }
      case null:
        break;
    }
  }

  void _reportError(String message) {
    if (_errorReported) {
      return;
    }
    if (_fallbackExperimentalProfile(message)) {
      return;
    }
    _errorReported = true;
    if (mounted) {
      setState(() => _error = message);
    }
    widget.onError?.call(message);
  }

  void _handleNativePlaybackProfile(
    ohos_plugin.OhosPlaybackProfileEvent event,
  ) {
    final controller = _controller;
    if (controller == null ||
        !_isCurrent(_controllerGeneration, controller) ||
        // ignore: invalid_use_of_visible_for_testing_member
        event.textureId != controller.textureId) {
      return;
    }
    if (event.status ==
        ohos_plugin.OhosPlaybackProfileStatus.fallbackSystemDefault) {
      _fallbackExperimentalProfile('native playback strategy fallback');
    }
  }

  bool _fallbackExperimentalProfile(String message) {
    if (!_activePlaybackProfileDecision.isExperimental ||
        _profileFallbackInProgress ||
        _lowLatencyDisabledSessionGeneration == widget.sessionGeneration) {
      return false;
    }
    _profileFallbackInProgress = true;
    _lowLatencyDisabledSessionGeneration = widget.sessionGeneration;
    Log.w(
      '[ohos-player] 实验低延迟回退稳定档 '
      'session=${widget.sessionGeneration} player=${widget.revision} '
      'reason=${message.replaceAll(RegExp(r'https?://\S+'), '<redacted>')}',
    );
    widget.onPlaybackProfileChanged?.call(
      widget.sessionGeneration,
      widget.revision,
      const OhosPlaybackProfileDecision(
        profile: ohos_plugin.OhosPlaybackProfile.stable,
        reason: OhosPlaybackProfileDecisionReason.sessionFallback,
      ),
    );
    unawaited(_initialize());
    return true;
  }

  @override
  void dispose() {
    _initializationGeneration++;
    _watchdogTimer?.cancel();
    _firstFrameTimer?.cancel();
    _firstFrameSubscription?.cancel();
    _telemetrySubscription?.cancel();
    _profileSubscription?.cancel();
    _releaseController();
    super.dispose();
  }

  void _releaseController() {
    final controller = _controller;
    if (controller == null) return;
    final listener = _controllerListener;
    _controller = null;
    _controllerGeneration = null;
    _controllerListener = null;
    if (listener != null) {
      controller.removeListener(listener);
    }
    widget.onControllerDisposed?.call(controller);
    _pendingControllerRelease = _disposeController(controller);
  }

  static Future<void> _disposeController(VideoPlayerController controller) async {
    try {
      await controller.dispose().timeout(_initializationTimeout);
    } catch (error, stackTrace) {
      Log.e('释放鸿蒙播放器失败: $error', stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text('播放失败\n$_error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white)),
        ),
      );
    }
    if (!_ready) {
      return const Center(child: CircularProgressIndicator());
    }

    final controller = _controller;
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final intrinsicRatio = controller.value.aspectRatio > 0
        ? controller.value.aspectRatio
        : 16 / 9;
    final displayRatio = widget.forcedAspectRatio ?? intrinsicRatio;
    final size = controller.value.size;
    final width = size.width > 0 ? size.width : displayRatio * 100;
    final height = size.height > 0 ? size.height : 100.0;
    final video = ClipRect(
      child: FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: width,
          height: height,
          child: VideoPlayer(controller),
        ),
      ),
    );
    if (widget.forcedAspectRatio != null) {
      return Center(
        child: AspectRatio(
          aspectRatio: widget.forcedAspectRatio!,
          child: video,
        ),
      );
    }
    return SizedBox.expand(child: video);
  }
}
