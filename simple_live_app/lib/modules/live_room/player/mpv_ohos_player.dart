// libmpv-backed HarmonyOS live room player. Drop-in replacement for
// [OhosVideoPlayer]: identical constructor surface and identical external
// behavior contract (error/telemetry/first-frame/completed callbacks), but
// rendering goes mpv (gpu-next + Vulkan) -> Flutter texture and decoding is
// OHCodec hardware via libmpv.
//
// The playback health watchdogs are reused verbatim from ohos_video_player.dart
// (detectOhosPlaybackHealthIssue et al., marked visibleForTesting there) so the
// room-level failover policies behave identically across the two backends.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/modules/live_room/player/mpv_ohos_controller.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_playback_profile_policy.dart';
// ignore: implementation_imports
import 'package:simple_live_app/modules/live_room/player/ohos_video_player.dart';
import 'package:simple_live_app/services/ohos_playback_capabilities_service.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_ohos/video_player_ohos.dart'
    show OhosPlaybackProfile;

class MpvOhosPlayer extends StatefulWidget {
  const MpvOhosPlayer({
    super.key,
    required this.url,
    required this.revision,
    this.headers,
    this.onStartupError,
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
    this.initiallyPaused = false,
    required this.sessionGeneration,
    required this.requestedPlaybackProfile,
    this.diagnosticQuality,
  });

  final String url;
  final int revision;
  final Map<String, String>? headers;
  /// True when the room has assigned a replacement player revision.
  final Future<bool> Function(int revision)? onStartupError;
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
  final double initialVolume;
  final bool initiallyPaused;
  final int sessionGeneration;
  final String requestedPlaybackProfile;
  /// Present for Kuaishou so quality labels can be checked against the
  /// decoded video and native surface sizes without logging signed URLs.
  final String? diagnosticQuality;

  @override
  State<MpvOhosPlayer> createState() => _MpvOhosPlayerState();
}

class _MpvOhosPlayerState extends State<MpvOhosPlayer> {
  static const _initializationTimeout = Duration(seconds: 15);
  static const _watchdogInterval = Duration(seconds: 1);

  /// Overall bound for opening the stream. Nothing else guards this window:
  /// short buffering/first-frame watchdogs would false-positive while mpv is
  /// still busy with the previous room's teardown during fast switching.
  static const _connectTimeout = Duration(seconds: 20);

  /// First frame must present within this window once the stream opened.
  static const _firstFrameAfterLoadedTimeout = Duration(seconds: 8);

  MpvOhosVideoController? _controller;
  VoidCallback? _controllerListener;
  int _initializationGeneration = 0;
  bool _ready = false;
  bool _errorReported = false;
  String? _error;
  Timer? _watchdogTimer;
  Timer? _firstFrameTimer;
  DateTime? _bufferingSince;
  DateTime _lastProgressAt = DateTime.now();
  Duration _lastPosition = Duration.zero;
  bool _hasObservedProgress = false;
  DateTime? _lastHeartbeatAt;
  bool _hasObservedHeartbeat = false;
  DateTime? _monitoringSince;
  bool _unobservableReported = false;
  bool _completionReported = false;
  bool _firstFrameRendered = false;
  Size? _lastRenderedSize;
  Size? _lastRenderedSurfaceSize;
  bool _lastRenderedVisualReady = false;
  String? _lastRenderedError;
  int? _lowLatencyDisabledSessionGeneration;
  bool _profileFallbackInProgress = false;
  OhosPlaybackProfileDecision _activePlaybackProfileDecision =
      const OhosPlaybackProfileDecision(
    profile: OhosPlaybackProfile.stable,
    reason: OhosPlaybackProfileDecisionReason.stableRequested,
  );

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void didUpdateWidget(covariant MpvOhosPlayer oldWidget) {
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
    // initial orientation before mpv is created.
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
    _lastRenderedSize = null;
    _lastRenderedSurfaceSize = null;
    _lastRenderedVisualReady = false;
    _lastRenderedError = null;
    _ready = false;
    _errorReported = false;
    _error = null;
    _resetPlaybackHealth();
    if (mounted) {
      setState(() {});
    }

    final initiallyPaused = widget.initiallyPaused;
    final controller = MpvOhosVideoController(
      url: widget.url,
      httpHeaders: widget.headers ?? const <String, String>{},
    );
    _controller = controller;
    _controllerListener = () => _handleValueChanged(controller);
    controller.addListener(_controllerListener!);
    _wireMpvCallbacks(controller);
    widget.onControllerReady?.call(controller);
    try {
      await controller.mpvCreate().timeout(_initializationTimeout);
      if (!_isCurrent(generation, controller)) {
        return;
      }
      await controller.initialize();
      await controller.applyPlaybackProfile(
          lowLatency: profileDecision.isExperimental);
      await controller.applyUserOverrides();
      if (!_isCurrent(generation, controller)) {
        return;
      }
      await controller.setVolume(widget.initialVolume.clamp(0.0, 1.0));
      if (initiallyPaused) await controller.pause();
      await controller.mpvLoad(
        url: widget.url,
        headers: widget.headers ?? const <String, String>{},
      );
      if (initiallyPaused) {
        await controller.pause();
      } else {
        await controller.play();
      }
      if (!_isCurrent(generation, controller)) {
        return;
      }
      setState(() => _ready = true);
      // Stream-open window: only the long connect timeout guards it; the
      // spinner keeps running until the stream opens and the first frame
      // presents. Buffering watchdog starts with the first presented frame.
      await controller.waitForFileLoaded(_connectTimeout);
      if (!_isCurrent(generation, controller)) {
        return;
      }
      if (!initiallyPaused) _startFirstFrameTimeout(generation, controller);
      _handleValueChanged(controller);
    } catch (e) {
      if (!_isCurrent(generation, controller)) {
        return;
      }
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

  void _wireMpvCallbacks(MpvOhosVideoController controller) {
    final playerRevision = widget.revision;
    controller.onFirstFrameDecoded = () {
      if (!mounted ||
          _errorReported ||
          !identical(_controller, controller) ||
          _firstFrameRendered) {
        return;
      }
      _firstFrameRendered = true;
      _firstFrameTimer?.cancel();
      _firstFrameTimer = null;
      widget.onFirstFrame?.call(playerRevision);
      _startWatchdog();
    };
    controller.onHeartbeat = (DateTime at, Duration position) {
      if (!mounted || !identical(_controller, controller)) {
        return;
      }
      _lastHeartbeatAt = at;
      _hasObservedHeartbeat = true;
      widget.onTelemetry?.call(
        playerRevision,
        OhosPlaybackTelemetry(
          heartbeatAt: at,
          position: position,
        ),
      );
    };
    controller.onCacheDuration = (DateTime? sampledAt, Duration? cacheTime) {
      if (!mounted || !identical(_controller, controller)) {
        return;
      }
      widget.onTelemetry?.call(
        playerRevision,
        OhosPlaybackTelemetry(
          cacheDuration: cacheTime,
          cacheSampledAt: sampledAt,
          hasCacheUpdate: true,
        ),
      );
    };
    controller.onFatal = (String message) {
      if (!mounted ||
          playerRevision != widget.revision ||
          !identical(_controller, controller)) {
        return;
      }
      _reportError(message);
    };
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

  bool _isCurrent(int generation, MpvOhosVideoController controller) {
    return mounted &&
        !_errorReported &&
        generation == _initializationGeneration &&
        identical(_controller, controller);
  }

  void _handleValueChanged(MpvOhosVideoController controller) {
    if (!identical(_controller, controller)) {
      return;
    }
    final value = controller.value;
    if (widget.diagnosticQuality != null &&
        value.size.width > 0 &&
        value.size.height > 0 &&
        (_lastRenderedSize != value.size ||
            _lastRenderedSurfaceSize != controller.surfaceSize)) {
      final video = value.size;
      final surface = controller.surfaceSize;
      Log.i('[mpv-ks-quality] quality=${widget.diagnosticQuality} '
          'source=${widget.url.hashCode.toRadixString(16)} '
          'playerGeneration=${widget.revision} '
          'video=${video.width.toInt()}x${video.height.toInt()} '
          'surface=${surface.width.toInt()}x${surface.height.toInt()}');
    }
    final shouldRebuild = _lastRenderedSize != value.size ||
        _lastRenderedSurfaceSize != controller.surfaceSize ||
        _lastRenderedVisualReady != controller.visualReady ||
        _lastRenderedError != value.errorDescription;
    _lastRenderedSize = value.size;
    _lastRenderedSurfaceSize = controller.surfaceSize;
    _lastRenderedVisualReady = controller.visualReady;
    _lastRenderedError = value.errorDescription;
    if (shouldRebuild && mounted) {
      setState(() {});
    }
    widget.onValueChanged?.call(value);
    widget.onGenerationValueChanged?.call(widget.revision, value);
    if (_controller?.eofReached == true && !_completionReported) {
      _completionReported = true;
      widget.onCompleted?.call();
    }
    if (value.hasError) {
      _reportError(value.errorDescription ?? 'unknown player error');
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
    _lastHeartbeatAt = null;
    _hasObservedHeartbeat = false;
    _monitoringSince = null;
    _unobservableReported = false;
    _completionReported = false;
    _firstFrameRendered = false;
  }

  void _startFirstFrameTimeout(
    int generation,
    MpvOhosVideoController controller,
  ) {
    _firstFrameTimer?.cancel();
    if (_firstFrameRendered) {
      return;
    }
    _firstFrameTimer = Timer(_firstFrameAfterLoadedTimeout, () {
      if (_isCurrent(generation, controller) && !_firstFrameRendered) {
        _reportError(
          '超过 ${_firstFrameAfterLoadedTimeout.inSeconds} 秒未出画，正在重试',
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
        _reportError(
          '缓冲超过 ${ohosBufferingTimeout.inSeconds} 秒，正在重试',
        );
      case OhosPlaybackHealthIssue.playbackStall:
        _reportError(
          '播放停滞超过 ${ohosPlaybackStallTimeout.inSeconds} 秒，正在重试',
        );
      case OhosPlaybackHealthIssue.playbackUnobservable:
        if (!_unobservableReported) {
          _unobservableReported = true;
          Log.d('[mpv-player] progress and heartbeat unavailable, watchdog '
              'reduced to buffering timeout only');
        }
      case null:
        break;
    }
  }

  void _reportError(String message) {
    if (!mounted || _errorReported) {
      return;
    }
    if (_fallbackExperimentalProfile(message)) {
      return;
    }
    final controller = _controller;
    if (controller != null) {
      unawaited(controller.stopPlayback());
    }
    _errorReported = true;
    final recover = widget.onStartupError;
    if (!_firstFrameRendered && recover != null) {
      _firstFrameTimer?.cancel();
      setState(() => _ready = false);
      unawaited(_recoverStartup(recover));
      return;
    }
    if (mounted) {
      setState(() => _error = message);
    }
    widget.onError?.call(message);
  }

  Future<void> _recoverStartup(Future<bool> Function(int) recover) async {
    final generation = _initializationGeneration;
    try {
      if (await recover(widget.revision)) return;
    } catch (error) {
      Log.w('[mpv-player] startup recovery failed: ${error.runtimeType}');
    }
    if (mounted && generation == _initializationGeneration) {
      setState(() => _error = '请刷新或切换线路');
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
      '[mpv-player] experimental low-latency profile fell back to stable '
      'session=${widget.sessionGeneration} player=${widget.revision} '
      'reason=${message.replaceAll(RegExp(r'https?://\S+'), '<redacted>')}',
    );
    widget.onPlaybackProfileChanged?.call(
      widget.sessionGeneration,
      widget.revision,
      const OhosPlaybackProfileDecision(
        profile: OhosPlaybackProfile.stable,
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
      return const SizedBox.expand(
        child: ColoredBox(
          color: Colors.black,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final controller = _controller;
    if (controller == null) {
      return const SizedBox.expand(
        child: ColoredBox(
          color: Colors.black,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final size = controller.value.size;
    // Mirrors media_kit_video's visibility gating (video_texture.dart):
    // keep the Texture hidden until the video dimensions are known. The mpv
    // surface is shared across rooms, so rendering it before the first frame
    // would briefly show the previous room's last picture.
    final sizeKnown =
        size.width > 0 && size.height > 0 && controller.visualReady;
    // The native buffer follows the stream's display aspect (never this
    // widget's layout) and the texture sits in a SizedBox of exactly the
    // buffer size under FittedBox. The fit is the user's scale-mode choice
    // (contain by default, fill/cover for stretch/crop) — identical to the
    // ohos_video_player path — so fullscreen/rotation/layout changes neither
    // trigger a vo reconfig (no spinner, no flash) nor override the chosen
    // scale mode. The buffer geometry still matches the stream's aspect, so
    // `contain` keeps the picture undistorted while `fill`/`cover` apply the
    // requested stretch/crop on top.
    final surface = controller.surfaceSize;
    final video = sizeKnown
        ? ClipRect(
            child: FittedBox(
              fit: widget.fit,
              child: SizedBox(
                width: surface.width,
                height: surface.height,
                child: Texture(textureId: controller.textureId),
              ),
            ),
          )
        : const SizedBox.expand(
            child: ColoredBox(
              color: Colors.black,
              child: Center(child: CircularProgressIndicator()),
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
