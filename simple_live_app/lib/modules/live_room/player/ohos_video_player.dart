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

/// State name from the native telemetry payload (`nativeState`), i.e. the
/// part of detail before the opening parenthesis.
///
/// detail looks like `completed(prepared=true frame=true gen=2)`; the detail
/// prefix is reused instead of adding fields to the telemetry structure the
/// plugin already publishes. Returns null for non-`nativeState` events.
@visibleForTesting
String? ohosNativeStateName(
  ohos_plugin.OhosPlaybackTelemetryEvent event,
) {
  if (event.kind != ohos_plugin.OhosPlaybackTelemetryKind.nativeState) {
    return null;
  }
  final detail = event.detail;
  if (detail == null) {
    return null;
  }
  final paren = detail.indexOf('(');
  return (paren < 0 ? detail : detail.substring(0, paren)).trim();
}

/// Authoritative detection of AVPlayer declaring "played to the end / stream
/// ended" (native telemetry -> recovery chain).
///
/// This exists because on a `completed` event the video_player fork runs
/// `pause().then((_) => seekTo(value.duration))` (video_player.dart in the
/// forked flutter_packages dep), which produces two separate
/// notifyListeners: in the first snapshot `isPlaying` is already false but
/// position is still mid-video; in the second position reaches duration but
/// the previous snapshot no longer had `isPlaying` true. So the frame
/// [looksLikeOhosPlaybackCompleted] needs (`previous.isPlaying == true` and
/// position at the end) can never be observed by construction, and on
/// HarmonyOS the `onCompleted` -> `mediaEnd` retry/line-switch chain was
/// never triggered. The desktop mpv path passes `player.stream.completed`
/// straight to `mediaEnd()` (player_controller.dart) and has no such
/// problem. Here the native `endOfStream` / `state == completed` signal is
/// used directly as completion evidence, aligning HarmonyOS with the desktop
/// semantics.
@visibleForTesting
bool isOhosNativeCompletionEvent(
  ohos_plugin.OhosPlaybackTelemetryEvent event,
) {
  switch (event.kind) {
    case ohos_plugin.OhosPlaybackTelemetryKind.nativeEndOfStream:
      return true;
    case ohos_plugin.OhosPlaybackTelemetryKind.nativeState:
      return ohosNativeStateName(event) == 'completed';
    case ohos_plugin.OhosPlaybackTelemetryKind.playbackTime:
    case ohos_plugin.OhosPlaybackTelemetryKind.cachedDuration:
    case ohos_plugin.OhosPlaybackTelemetryKind.bufferingPercent:
    case ohos_plugin.OhosPlaybackTelemetryKind.audioInterrupt:
    case ohos_plugin.OhosPlaybackTelemetryKind.nativeIgnoredError:
      return false;
  }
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
    this.loopPlayback = false,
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

  /// Record/replay sources only: let the native AVPlayer loop (`loop=true`).
  ///
  /// True only when the room detail says it is a recording
  /// (`LiveRoomDetail.isRecord`; in practice only Douyu `videoLoop==1` and
  /// Kuaishou `isRecord` carry this semantics). The SDK documents `loop` as
  /// not supported in live mode, and the native `setLooping` guard
  /// `duration > 0` is bypassed whenever `isLooping` is true (it cannot block
  /// a live source), so this switch must be gated on the Dart side by the
  /// record flag.
  ///
  /// With it, "record finished" never produces a completed event (native
  /// rewinds and keeps playing), so the completion chain cannot tear the
  /// player down and rebuild it in the background -- and a freshly created
  /// background AVPlayer typically fails to start audio, which is exactly
  /// the reported "audio stops after backgrounding".
  final bool loopPlayback;

  @override
  State<OhosVideoPlayer> createState() => _OhosVideoPlayerState();
}

class _OhosVideoPlayerState extends State<OhosVideoPlayer> {
  static const _initializationTimeout = Duration(seconds: 15);
  static const _watchdogInterval = Duration(seconds: 1);

  VideoPlayerController? _controller;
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
    _activePlaybackProfileDecision = profileDecision;
    _profileFallbackInProgress = false;
    widget.onPlaybackProfileChanged?.call(
      widget.sessionGeneration,
      widget.revision,
      profileDecision,
    );
    final previousController = _controller;
    final previousListener = _controllerListener;
    if (previousController != null) {
      if (previousListener != null) {
        previousController.removeListener(previousListener);
      }
      widget.onControllerDisposed?.call(previousController);
      unawaited(previousController.dispose());
    }
    _controller = null;
    _controllerListener = null;
    _ready = false;
    _errorReported = false;
    _error = null;
    _resetPlaybackHealth();
    if (mounted) {
      setState(() {});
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
      // Record/replay rooms: enable native looping (`loop=true` -> rewind at
      // endOfStream). Then "record finished" never produces a completed
      // event, so the completion chain cannot tear the player down and
      // rebuild it while in background (see the background guard in the
      // controller's _handleMediaEnd).
      //
      // Separate try: some sources may reject `loop` (e.g. unknown length);
      // on failure keep the old behavior and let the completion chain handle
      // it -- an extra setting must not break playback entirely.
      if (widget.loopPlayback) {
        try {
          await controller.setLooping(true);
        } catch (_) {
          // Ignore: fall back to the original rebuild-on-completion path.
        }
        if (!_isCurrent(generation, controller)) {
          return;
        }
      }
      await controller.setVolume(widget.initialVolume.clamp(0.0, 1.0));
      await controller.play();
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
      // After an initialization timeout/failure an AVPlayer may still exist
      // on the native side: detach and dispose it just like the old
      // controller is released above, to avoid leaking a dangling native
      // player.
      final failedListener = _controllerListener;
      if (failedListener != null) {
        controller.removeListener(failedListener);
      }
      _controllerListener = null;
      if (identical(_controller, controller)) {
        _controller = null;
      }
      widget.onControllerDisposed?.call(controller);
      unawaited(controller.dispose());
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

  bool _isCurrent(int generation, VideoPlayerController controller) {
    return mounted &&
        generation == _initializationGeneration &&
        identical(_controller, controller);
  }

  void _handleValueChanged(VideoPlayerController controller) {
    if (!identical(_controller, controller)) {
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
    if (!mounted) {
      return;
    }

    if (controller == null) {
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

    // The native AVPlayer end signal is the only reliable completion
    // evidence. The video_player fork turns a `completed` event into
    // `pause().then(seekTo(value.duration))`, i.e. two independent
    // notifyListeners rounds, so `looksLikeOhosPlaybackCompleted` never sees
    // the snapshot it needs (see isOhosNativeCompletionEvent). Driving the
    // recovery chain from the native end-of-stream/completed signal instead
    // avoids that structurally broken heuristic.
    if (!_completionReported && _isNativeCompletion(event)) {
      _completionReported = true;
      widget.onCompleted?.call();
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

  /// Authoritative per-player-instance verdict from the native side that this
  /// player finished / its stream ended (see isOhosNativeCompletionEvent).
  static bool _isNativeCompletion(
    ohos_plugin.OhosPlaybackTelemetryEvent event,
  ) =>
      isOhosNativeCompletionEvent(event);

  void _handleNativeFirstFrame(ohos_plugin.OhosFirstFrameEvent event) {
    final controller = _controller;
    if (!mounted || controller == null || _firstFrameRendered) {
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
    if (!mounted ||
        !_ready ||
        controller == null ||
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
    if (!mounted ||
        controller == null ||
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
    final controller = _controller;
    final listener = _controllerListener;
    if (controller != null) {
      if (listener != null) {
        controller.removeListener(listener);
      }
      widget.onControllerDisposed?.call(controller);
      controller.dispose();
    }
    super.dispose();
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
