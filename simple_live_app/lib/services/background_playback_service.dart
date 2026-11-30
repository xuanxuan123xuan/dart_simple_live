import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:video_player/video_player.dart';

class BackgroundPlaybackService {
  BackgroundPlaybackService._()
      : _channel = const MethodChannel('simple_live/background_playback'),
        _eventChannel =
            const EventChannel('simple_live/background_playback/events'),
        _isSupported = _defaultIsSupported,
        _isOhos = _defaultIsOhos,
        ohosVerifyInterval = _ohosVerifyInterval,
        ohosStartRetryInterval = _ohosStartRetryInterval {
    _channel.setMethodCallHandler(_handleNativeControl);
    _listenOhosTaskEvents();
  }

  @visibleForTesting
  BackgroundPlaybackService.test({
    required MethodChannel channel,
    EventChannel? eventChannel,
    bool supported = true,
    bool ohos = true,
    this.ohosVerifyInterval = _ohosVerifyInterval,
    this.ohosStartRetryInterval = _ohosStartRetryInterval,
  })  : _channel = channel,
        _eventChannel = eventChannel,
        _isSupported = (() => supported),
        _isOhos = (() => ohos) {
    _channel.setMethodCallHandler(_handleNativeControl);
    _listenOhosTaskEvents();
  }

  static final BackgroundPlaybackService instance =
      BackgroundPlaybackService._();

  static bool _defaultIsSupported() =>
      Platform.isAndroid || Platform.isIOS || Utils.isOhos;
  static bool _defaultIsOhos() => Utils.isOhos;

  final MethodChannel _channel;
  final EventChannel? _eventChannel;
  final bool Function() _isSupported;
  final bool Function() _isOhos;
  Future<void> Function(String control)? _androidControlHandler;

  bool _running = false;
  VideoPlayerController? _ohosController;
  Future<void> _transition = Future<void>.value();

  /// Emitted when the system interfered with the continuous task (revoked /
  /// suspended / drift found while verifying).
  ///
  /// The argument is a short human-readable sentence that the live room page
  /// writes into its danmaku list as a system message. It is a callback
  /// rather than an in-service toast because this service is a global
  /// singleton: only the room controller knows which page's danmaku list to
  /// write to.
  void Function(String message)? onTaskInterrupt;

  /// Set when the previous process was killed by the system (APP_KILLED,
  /// which per the official docs is only delivered on the next launch).
  ///
  /// Exposed as a property with a setter rather than a plain field: this
  /// event can arrive right after the watcher is attached, while the live
  /// room controller does not exist yet (cold start). Dropping it then would
  /// lose the only record of why the process died, so the message is
  /// buffered and replayed once a handler registers.
  void Function(String message)? get onPreviousKill => _onPreviousKill;
  set onPreviousKill(void Function(String message)? value) {
    _onPreviousKill = value;
    final String? pending = _pendingKillMessage;
    if (value != null && pending != null) {
      _pendingKillMessage = null;
      value(pending);
    }
  }

  void Function(String message)? _onPreviousKill;
  String? _pendingKillMessage;

  StreamSubscription<dynamic>? _taskEventSubscription;
  DateTime? _lastOhosVerifyAt;
  DateTime? _lastOhosStartAttemptAt;

  /// How long to wait before re-requesting the task after a failed or lost
  /// start. Defaults to 20 seconds; tests can inject a shorter value.
  ///
  /// Same magnitude as `REASSERT_DELAY_MS` on the native side: the official
  /// bgtask-design-formula forbids re-requesting a continuous task
  /// immediately after the system cancelled or paused it. As soon as
  /// `_running` falls back to false, playback progress callbacks walk
  /// straight into start(), so Dart needs this independent gate; otherwise
  /// the recovery mechanism itself would become a new source of violations.
  final Duration ohosStartRetryInterval;

  /// Minimum interval between safety verification checks. Defaults to 30
  /// seconds; tests can inject a shorter value.
  ///
  /// Deliberately does NOT create a new Timer: on HarmonyOS every extra
  /// periodic Dart task in the background is one more wakeup, and the
  /// official management rule is exactly "background load persistently above
  /// typical load". The check piggybacks on `updatePlaybackState`, which
  /// happens anyway; it only adds one lightweight IPC while actually playing
  /// and once the interval has elapsed. Negligible cost, and it covers the
  /// case where the system revoked the task while both local flags still
  /// claim it is alive -- a state that would never self-heal.
  final Duration ohosVerifyInterval;

  static const Duration _ohosStartRetryInterval = Duration(seconds: 20);
  static const Duration _ohosVerifyInterval = Duration(seconds: 30);

  /// Last task status reported by the system (log/diagnostics only, never
  /// used for decisions).
  Map<String, dynamic> get lastOhosTaskStatus =>
      Map<String, dynamic>.unmodifiable(_lastStatus);
  Map<String, dynamic> _lastStatus = const <String, dynamic>{};

  /// How many times the task has been revoked by the system (including
  /// drift found by verification).
  int get taskInterruptCount => _interruptCount;
  int _interruptCount = 0;

  void _listenOhosTaskEvents() {
    final channel = _eventChannel;
    if (channel == null || !_isOhos()) return;
    if (_taskEventSubscription != null) return;
    // The native EventChannel has a single sink: a second listen would
    // invalidate the previous subscription, so this must be attached exactly
    // once (the class is a singleton, but the .test() constructor goes
    // through here too).
    _taskEventSubscription =
        channel.receiveBroadcastStream().listen(
      (dynamic event) {
        _handleOhosTaskEvent(event);
      },
      onError: (Object error) {
        Log.logPrint('ohos task event stream error: $error');
      },
    );
  }

  /// Handles one event pushed by the native side (status / taskInterrupt /
  /// processKilled).
  void _handleOhosTaskEvent(dynamic event) {
    if (event is! Map) return;
    final Map<Object?, Object?> payload = event;
    final String type = '${payload['type']}';
    if (type == 'status') {
      _lastStatus = payload.map(
        (Object? key, Object? value) => MapEntry<String, dynamic>(
          '$key',
          value,
        ),
      );
      // Native is the only authority on the real task state. If it says the
      // task is gone, local state must follow; otherwise `_running` stays
      // stuck at true forever and every later start() blocks itself.
      final bool nativeRunning = payload['running'] == true;
      if (!nativeRunning && _running) {
        _running = false;
      }
      return;
    }
    if (type == 'taskInterrupt') {
      _interruptCount += 1;
      final String kind = '${payload['kind']}';
      final String reasonText = '${payload['reasonText']}';
      final String reasonName = '${payload['reasonName']}';
      _running = false;
      Log.logPrint(
        'ohos background task interrupted kind=$kind reason=$reasonName '
        'wasRunning=${payload['wasRunning']}',
      );
      if (kind == 'suspend') {
        // Suspended is not revoked: the task still exists, just not being
        // scheduled. Report it faithfully and do nothing else -- no
        // stop->start (the official docs forbid re-requesting a task the
        // system has paused).
        onTaskInterrupt?.call('系统已暂停直播的后台保活（$reasonText）');
        return;
      }
      onTaskInterrupt?.call('后台保活被系统收回（$reasonText），回到前台会自动恢复');
      return;
    }
    if (type == 'processKilled') {
      final String reason = '${payload['reason']}';
      final String exitMessage = '${payload['exitMessage']}';
      Log.logPrint(
        'previous process kill reason=$reason rss=${payload['killRssKb']}KB '
        'pss=${payload['killPssKb']}KB exit=$exitMessage',
      );
      _reportPreviousKill('上次直播中断的原因：$reason');
      return;
    }
  }

  /// The event payload only carries the reason; this assembles the one-line
  /// message for the user. Buffered until someone registers a handler.
  void _reportPreviousKill(String message) {
    final void Function(String)? handler = _onPreviousKill;
    if (handler == null) {
      _pendingKillMessage = message;
      return;
    }
    handler(message);
  }

  void attachOhosController(VideoPlayerController controller) {
    _ohosController = controller;
  }

  void detachOhosController(VideoPlayerController controller) {
    if (identical(_ohosController, controller)) {
      _ohosController = null;
    }
  }

  Future<void> syncOhosEnabled(bool enabled) async {
    if (!_isOhos()) return;
    // The settings-page switch takes this path directly (not through
    // setBackgroundPlayEnabled), so the mirror flag must be updated here too;
    // otherwise the self-healing path would keep requesting the task after
    // the switch was turned off.
    _backgroundPlayAllowed = enabled;
    final controller = _ohosController;
    if (enabled && controller?.value.isPlaying == true) {
      await start();
    } else if (!enabled) {
      await stop();
    }
  }

  Future<void> _handleNativeControl(MethodCall call) async {
    final androidHandler = _androidControlHandler;
    if (androidHandler != null && !_isOhos()) {
      await androidHandler(call.method);
      return;
    }
    final controller = _ohosController;
    if (controller == null || !controller.value.isInitialized) return;
    if (call.method == 'play') {
      await controller.play();
    } else if (call.method == 'pause') {
      await controller.pause();
    } else if (call.method == 'seek' ||
        call.method == 'rewind' ||
        call.method == 'fastForward') {
      await _handleOhosSeekCommand(controller, call);
    }
  }

  /// Handles drag and +/-15 commands from the media session / live view card:
  /// the system only forwards the action, the offset is computed here.
  ///
  /// Two necessary guards:
  /// 1. Ignore everything for live streams. A live stream's `duration`
  ///    is 0 and a seek on AVPlayer would not "jump back to live" (no such
  ///    seek exists), so any offset command is ignored for live content.
  /// 2. Normalize the unit. The API reference describes rewind and
  ///    fastForward arguments as milliseconds, but `skipIntervals` itself is
  ///    10/15/30 *seconds*, and the two sides are not consistent in practice.
  ///    A suggested step never exceeds a few minutes, so treat >=1000 as
  ///    milliseconds and anything smaller as seconds, then clamp each move
  ///    to +/-10 minutes so a single "+15" cannot land at the end of the
  ///    video.
  Future<void> _handleOhosSeekCommand(
    VideoPlayerController controller,
    MethodCall call,
  ) async {
    final duration = controller.value.duration;
    if (duration <= Duration.zero) return;
    final raw = (call.arguments as num?)?.toInt() ?? 0;
    if (call.method == 'seek') {
      final target = Duration(milliseconds: raw < 0 ? 0 : raw);
      await controller.seekTo(target > duration ? duration : target);
      return;
    }
    final stepMs = raw >= 1000 ? raw : raw * 1000;
    const capMs = 10 * 60 * 1000;
    final bounded = stepMs > capMs ? capMs : stepMs;
    final signed = call.method == 'rewind' ? -bounded : bounded;
    final target = controller.value.position + Duration(milliseconds: signed);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > duration ? duration : target);
    await controller.seekTo(clamped);
  }

  /// Registers the callback used by Android notification and media-session
  /// controls. The callback is intentionally owned by the player layer so
  /// this service remains usable with both media_kit and video_player.
  void setAndroidControlHandler(
    Future<void> Function(String control)? handler,
  ) {
    _androidControlHandler = handler;
  }

  /// The single entry point for start requests from the self-healing path.
  ///
  /// `_startInFlight` must be set in the *synchronous* phase: `start()` is
  /// queued, so if the flag were only set inside the queued body, another
  /// `updatePlaybackState` arriving before that body runs would still see
  /// `_running` false and no cooldown timestamp, and would dispatch a
  /// duplicate start.
  bool _startInFlight = false;

  Future<void> start() async {
    if (!_isSupported()) {
      return;
    }
    if (_running || _startInFlight) return;
    _startInFlight = true;
    // Record the time of every real request attempt: the self-healing path
    // rate-limits on it. Without it a failure would be followed by a storm
    // of requests driven by playback progress callbacks, which is exactly
    // the "repeatedly re-requesting after a revocation" that the official
    // docs prohibit.
    _lastOhosStartAttemptAt = DateTime.now();
    return _enqueue(() async {
      try {
        if (!_running) {
          await _channel.invokeMethod('start');
          _running = true;
        }
      } catch (e) {
        _running = false;
        Log.logPrint('background task start failed: $e');
        rethrow;
      } finally {
        _startInFlight = false;
      }
    });
  }

  /// Whether a start request is inside the cooldown of a recent failed try.
  bool get _startCooling {
    final DateTime? at = _lastOhosStartAttemptAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < ohosStartRetryInterval;
  }

  /// Asks native whether "we believe the task is running" matches "the
  /// system actually has it".
  ///
  /// Returns the system-side payload so callers (including tests) can assert
  /// on it directly. On a mismatch native resets its own running flag to
  /// false and pushes a taskInterrupt, so this class's `_running` falls back
  /// too and the next playback state callback re-requests the task.
  Future<Map<String, dynamic>> verifyOhosTask() async {
    if (!_isOhos()) return const <String, dynamic>{};
    _lastOhosVerifyAt = DateTime.now();
    Map<String, dynamic> result = const <String, dynamic>{};
    await _enqueue(() async {
      final dynamic raw = await _channel.invokeMethod('verifyTask');
      if (raw is Map) {
        result = raw.map(
          (Object? key, Object? value) => MapEntry<String, dynamic>(
            '$key',
            value,
          ),
        );
        if (result['audioTaskPresent'] != true) {
          _running = false;
        }
      }
    });
    return result;
  }

  Future<void> updateMetadata({
    required String assetId,
    required String siteId,
    required String roomId,
    required String title,
    required String artist,
    required String album,
    String? artwork,
  }) async {
    if (!_isOhos()) return;
    return _enqueue(() async {
      await _channel.invokeMethod('updateMetadata', {
        'assetId': assetId,
        'siteId': siteId,
        'roomId': roomId,
        'title': title,
        'artist': artist,
        'album': album,
        if (artwork != null && artwork.trim().isNotEmpty)
          'artwork': artwork.trim(),
      });
    });
  }

  Future<void> updatePlaybackState({
    required bool playing,
    Duration position = Duration.zero,
    Duration duration = Duration.zero,
    Duration buffered = Duration.zero,
  }) async {
    if (!_isSupported()) return;
    await _enqueue(() async {
      await _channel.invokeMethod('setPlaybackState', {
        'playing': playing,
        // The HarmonyOS media session / live view progress bar is drawn from
        // these three values; Android only reads playing and ignores extra
        // keys, so both platforms share one method name.
        if (_isOhos()) 'positionMs': position.inMilliseconds,
        if (_isOhos()) 'durationMs': duration.inMilliseconds,
        if (_isOhos()) 'bufferedMs': buffered.inMilliseconds,
      });
    });
    // Self-healing and verification must run *outside* the queue:
    // `verifyOhosTask`/`start` enqueue themselves, and awaiting them from
    // inside a queued body would wait on the queue itself and deadlock.
    //
    // This is hooked here instead of a separate Timer because the player
    // side already drives `updatePlaybackState` from playback events (and at
    // worst once per its 30 s keep-alive sync while playing). Reusing it
    // means keeping the task alive adds no new periodic work at all -- and
    // extra background periodic work is precisely the management trigger we
    // want to avoid.
    if (_isOhos()) {
      await _maintainOhosTask(playing);
    }
  }

  /// While playing, makes sure the audioPlayback continuous task really is
  /// registered with the system.
  ///
  /// Three cases:
  /// 1. The task is gone (revoked by the system; `_running` was already
  ///    lowered by the event stream or by verification) and not in cooldown
  ///    -> issue one start immediately. This is the only path that can
  ///    recover from "killed mid-run in the background": the playback-driven
  ///    callers only reach start() when the playing state changes, so after
  ///    a silent revocation they never get another chance.
  /// 2. The task is there but has not been verified for more than
  ///    [ohosVerifyInterval] -> verify once (flags can lie).
  /// 3. User paused / turned off background playback in-app -> never touch
  ///    anything; requesting a task while not playing is prohibited.
  Future<void> _maintainOhosTask(bool playing) async {
    if (!playing || !_backgroundPlayAllowed) return;
    if (!_running) {
      if (_startInFlight || _startCooling) return;
      await start();
      return;
    }
    final DateTime? at = _lastOhosVerifyAt;
    final bool due =
        at == null || DateTime.now().difference(at) >= ohosVerifyInterval;
    if (!due) return;
    await verifyOhosTask();
  }

  /// Tells the system whether this app keeps playing after going to
  /// background.
  ///
  /// The value must stay in sync with the in-app "background playback"
  /// switch. The AVSession here is created as an `audio` session, whose
  /// BackgroundPlayMode already defaults to ENABLE_BACKGROUND_PLAY per the
  /// official docs, so nothing is sent when enabling; this call only matters
  /// for turning it off (DISABLE_BACKGROUND_PLAY).
  Future<void> setBackgroundPlayEnabled(bool enabled) async {
    _backgroundPlayAllowed = enabled;
    if (!_isOhos()) return;
    return _enqueue(() async {
      await _channel
          .invokeMethod('setBackgroundPlayEnabled', {'enabled': enabled});
    });
  }

  /// Mirror of the in-app "background playback" switch; once off, the
  /// self-healing path must never request the task again.
  bool _backgroundPlayAllowed = true;

  Future<void> stop() async {
    if (!_isSupported()) {
      return;
    }
    return _enqueue(() async {
      if (!_running) return;
      await _channel.invokeMethod('stop');
      _running = false;
    });
  }

  Future<void> release() async {
    if (!_isOhos()) return;
    return _enqueue(() async {
      // Native release is intentionally unconditional: it also cleans up a
      // task whose successful start reply was lost during engine shutdown.
      await _channel.invokeMethod('release');
      _running = false;
    });
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    _transition = _transition.then((_) async {
      try {
        await operation();
      } catch (e) {
        Log.logPrint(e);
      }
    });
    return _transition;
  }
}
