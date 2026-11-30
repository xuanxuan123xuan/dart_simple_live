import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_video_player.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_ohos/video_player_ohos.dart' as ohos_plugin;

VideoPlayerValue _value({
  required Duration position,
  Duration duration = Duration.zero,
  bool playing = false,
  bool buffering = false,
}) {
  return VideoPlayerValue(
    duration: duration,
    position: position,
    isInitialized: true,
    isPlaying: playing,
    isBuffering: buffering,
  );
}

void main() {
  test('OHOS playback state owns a display lease and drives keep-awake', () {
    final player = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();

    expect(player, contains('initPlaybackDisplayLease();'));
    expect(player, contains('_setKeepScreenAwake(value.isPlaying);'));
    expect(player, contains('await releasePlaybackDisplayLease();'));
    expect(
      player,
      isNot(contains('if (!Utils.isOhos) {\n      _playbackDisplayLease')),
    );
  });

  test('OHOS assigns each source generation once and selects by headers', () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();

    expect(
      nativePlayer,
      contains('assignMediaSourceIfNeeded(generation: number)'),
    );
    expect(nativePlayer, contains('SOURCE_ASSIGNMENT_ASSIGNING'));
    expect(nativePlayer, contains('SOURCE_ASSIGNMENT_ASSIGNED'));
    expect(nativePlayer, contains('generation === this.playerGeneration'));
    expect(
      nativePlayer,
      contains(
        'this.disposed || creationGeneration !== this.playerGeneration',
      ),
    );
    expect(nativePlayer, contains('Object.keys(this.headers).length > 0'));
    expect(nativePlayer, contains('player.url = this.getIUri();'));
    expect(
      nativePlayer,
      contains('player.setMediaSource(mediaSource, playbackStrategy)'),
    );
    expect(nativePlayer, contains('Events.START_RENDER_FRAME'));
    expect(nativePlayer, contains('this.sendFirstFrame();'));
    expect(nativePlayer, contains('event.set("event", "firstFrame")'));
  });

  test('OHOS build targets the API 26 (dot-notation) SDK line', () {
    final buildProfile = File(
      'ohos/build-profile.json5',
    ).readAsStringSync();

    // v7 起抬到 API 26：点分制 "26.0.0"，且 compatible 与 target 一致。
    expect(
      buildProfile,
      contains('"compatibleSdkVersion": "26.0.0"'),
    );
    expect(
      buildProfile,
      contains('"targetSdkVersion": "26.0.0"'),
    );
  });

  test(
      'OHOS live buffering policy keeps stable defaults and low latency override',
      () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();
    final policyBuilder = RegExp(
      r'buildLivePlaybackStrategy\(\): media\.PlaybackStrategy \{([\s\S]*?)\n  \}',
    ).firstMatch(nativePlayer)!.group(1)!;

    expect(
      nativePlayer,
      contains('LOW_LATENCY_EXPERIMENTAL_MIN_API_VERSION: number = 12'),
    );
    expect(
      nativePlayer,
      contains(
          'deviceInfo.sdkApiVersion >= LOW_LATENCY_EXPERIMENTAL_MIN_API_VERSION'),
    );
    expect(
      policyBuilder,
      contains(
        'this.playbackProfile !== PLAYBACK_PROFILE_LOW_LATENCY_EXPERIMENTAL',
      ),
    );
    expect(policyBuilder, contains('return {};'));
    // preferredBufferDuration 是「总缓冲上限」（值×1MB，官方范围 [5,20]，默认 20），
    // 不是起播水线。旧值 1 等于只要 1MB 缓冲，会把直播饿成反复缓冲，故抬到下限 5。
    expect(
      policyBuilder,
      contains('preferredBufferDuration: LOW_LATENCY_BUFFER_CEILING_SECONDS'),
    );
    expect(
      nativePlayer,
      contains('LOW_LATENCY_BUFFER_CEILING_SECONDS: number = 5'),
    );
    // 真正的起播水线走 API 18 的 preferredBufferDurationForPlaying，按版本闸下发。
    // （不整段匹配：文件是 CRLF，跨行字面量会因行尾符失配。）
    expect(
      policyBuilder,
      contains('strategy.preferredBufferDurationForPlaying'),
    );
    expect(
      policyBuilder,
      contains('LOW_LATENCY_PLAYING_WATERLINE_SECONDS'),
    );
    expect(
      nativePlayer,
      contains(
        'if (deviceInfo.sdkApiVersion >= PLAYING_WATERLINE_MIN_API_VERSION)',
      ),
    );
    expect(policyBuilder, isNot(contains('thresholdForAutoQuickPlay')));

    bool supportsLowLatency(int sdkApiVersion) => sdkApiVersion >= 12;
    expect(supportsLowLatency(11), isFalse);
    expect(supportsLowLatency(12), isTrue);
    expect(supportsLowLatency(18), isTrue);
  });

  test('OHOS applies policy and prepare once per current generation', () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();
    final prepareCurrent = RegExp(
      r'prepareCurrentGeneration\([\s\S]*?\n  \}',
    ).firstMatch(nativePlayer)!.group(0)!;

    expect(nativePlayer, contains('playbackStrategyGeneration: number = -1'));
    expect(
        nativePlayer, contains('playbackStrategyTask: Promise<void> | null'));
    expect(nativePlayer, contains('prepareGeneration: number = -1'));
    expect(
      nativePlayer,
      contains('this.playbackStrategyGeneration = -1;'),
    );
    expect(nativePlayer, contains('this.prepareGeneration = -1;'));
    expect(
      nativePlayer,
      contains('this.playbackStrategyGeneration === generation'),
    );
    expect(prepareCurrent, contains('this.prepareGeneration === generation'));
    expect(
        prepareCurrent, contains('await this.applyPlaybackStrategyIfNeeded'));
    expect(
      prepareCurrent.indexOf('await this.applyPlaybackStrategyIfNeeded'),
      lessThan(prepareCurrent.indexOf('await player.prepare()')),
    );
    expect(nativePlayer, contains('await this.prepareCurrentGeneration('));
    expect(nativePlayer, contains('this.disposed = true;'));
    expect(nativePlayer, contains('this.playerGeneration += 1;'));
  });

  test('OHOS policy failures fall back without exposing source secrets', () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();
    final strategyLogging = RegExp(
      r'logPlaybackStrategy\([\s\S]*?\n  \}',
    ).firstMatch(nativePlayer)!.group(0)!;

    expect(nativePlayer, contains('await player.setPlaybackStrategy('));
    expect(
      nativePlayer,
      contains("this.logPlaybackStrategy('fallback-system-default'"),
    );
    expect(
      nativePlayer,
      contains('await player.setMediaSource(mediaSource, {});'),
    );
    expect(strategyLogging, contains('sdkApi='));
    expect(strategyLogging, contains('sourceKind='));
    expect(strategyLogging, isNot(contains('this.url')));
    expect(strategyLogging, isNot(contains('this.headers')));
  });

  test('OHOS app-owned latency chase remains disabled', () {
    final player = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();

    expect(player, contains('if (!Utils.isOhos) {'));
    expect(player, contains('await _liveLatencyChaser.start('));
    expect(player, contains('if (Utils.isOhos) return;'));
    expect(
      player,
      contains(
        'Utils.isOhos ? null : _liveLatencyChaser.recommendedSampleInterval',
      ),
    );
  });

  test('OHOS waits for a real native first frame and times it out', () {
    final player = File(
      'lib/modules/live_room/player/ohos_video_player.dart',
    ).readAsStringSync();
    final plugin = File(
      'third_party/video_player_ohos/lib/src/ohos_video_player.dart',
    ).readAsStringSync();

    expect(player, contains('OhosVideoPlayer.firstFrameEvents.listen'));
    expect(player, contains('event.textureId != currentTextureId'));
    expect(player, contains('_startFirstFrameTimeout(generation, controller)'));
    expect(player, contains('const ohosFirstFrameTimeout'));
    expect(plugin, contains("case 'firstFrame':"));
  });

  test('OHOS does not replace a starting player from background TCP timing',
      () {
    final controller = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();
    final scheduler = RegExp(
      r'void _scheduleAutoSelectFastestLine\([\s\S]*?'
      r'Future<void> _selectFastestLineAfterPlaybackStart',
    ).firstMatch(controller)!.group(0)!;

    expect(scheduler, contains('if (Utils.isOhos ||'));
  });

  test('OHOS fullscreen top bar stays positioned in placeholder states', () {
    final page = File(
      'lib/modules/live_room/live_room_page.dart',
    ).readAsStringSync();
    final placeholderBranches = RegExp(
      r'if \(controller\.showOfflineOverlay\)[\s\S]*?'
      r'var url = controller\.playUrls',
    ).firstMatch(page)!.group(0)!;
    final overlayBuilder = RegExp(
      r'Widget _buildOhosTopBarOverlay\([\s\S]*?'
      r'Widget _buildOhosTopBar\(',
    ).firstMatch(page)!.group(0)!;

    expect(
      '_buildOhosTopBarOverlay('.allMatches(placeholderBranches),
      hasLength(2),
    );
    expect(placeholderBranches, isNot(contains('_buildOhosTopBar(context)')));
    expect(overlayBuilder, contains('return AnimatedPositioned('));
    expect(overlayBuilder, contains('top: controlsVisible ? 0 :'));
  });

  test('OHOS native errors are structured and sanitized', () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();
    final sendError = RegExp(
      r'sendError\(error: BusinessError\): void \{([\s\S]*?)\n  \}',
    ).firstMatch(nativePlayer)!.group(1)!;

    for (final field in const [
      'nativeErrorCode',
      'nativeState',
      'sourceAssignmentState',
      'sourceKind',
      'prepared',
      'firstFrameRendered',
    ]) {
      expect(sendError, contains('details.set("$field"'));
    }
    expect(sendError, isNot(contains('url')));
    expect(sendError, isNot(contains('headers')));
    expect(sendError, contains(r'HarmonyOS AVPlayer error ${error.code}'));
    expect(nativePlayer, contains('this.sendError(err);'));
  });

  test('OHOS ignores only prepared non-fatal operation errors', () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();
    final ignoreError = RegExp(
      r'shouldIgnorePreparedPlaybackError\(error: BusinessError\): boolean \{([\s\S]*?)\n  \}',
    ).firstMatch(nativePlayer)!.group(1)!;

    expect(ignoreError, contains('this.prepared'));
    expect(ignoreError, contains('SOURCE_ASSIGNMENT_ASSIGNED'));
    expect(ignoreError, contains('OPERATE_ERROR'));
    expect(ignoreError, contains('AVPLAYER_STATE_ERROR'));
    expect(ignoreError, isNot(contains('5400103')));
    expect(
      nativePlayer,
      contains('if (this.shouldIgnorePreparedPlaybackError(err))'),
    );
  });

  test('reports continuous buffering after eight seconds', () {
    final started = DateTime(2026, 7, 14, 12);
    final value = _value(position: Duration.zero, buffering: true);

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: started.add(const Duration(seconds: 8)),
        bufferingSince: started,
        lastProgressAt: started,
        hasObservedProgress: false,
      ),
      OhosPlaybackHealthIssue.bufferingTimeout,
    );
  });

  test('reports a playback stall only after progress was observed', () {
    final progressedAt = DateTime(2026, 7, 14, 12);
    final value = _value(
      position: const Duration(seconds: 30),
      playing: true,
    );

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: progressedAt.add(const Duration(seconds: 12)),
        bufferingSince: null,
        lastProgressAt: progressedAt,
        hasObservedProgress: true,
      ),
      OhosPlaybackHealthIssue.playbackStall,
    );
    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: progressedAt.add(const Duration(minutes: 1)),
        bufferingSince: null,
        lastProgressAt: progressedAt,
        hasObservedProgress: false,
      ),
      isNull,
    );
  });

  test('buffer flicker cannot postpone a no-progress timeout forever', () {
    final progressedAt = DateTime(2026, 7, 14, 12);
    final value = _value(
      position: const Duration(seconds: 30),
      playing: true,
      buffering: true,
    );

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: progressedAt.add(const Duration(seconds: 12)),
        bufferingSince: progressedAt.add(const Duration(seconds: 10)),
        lastProgressAt: progressedAt,
        hasObservedProgress: true,
      ),
      OhosPlaybackHealthIssue.bufferingTimeout,
    );
  });

  test('native position falls back to the last known clock, not to zero', () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();
    final getPosition = RegExp(
      r'getPosition\(\): number \{([\s\S]*?)\n  \}',
    ).firstMatch(nativePlayer)!.group(1)!;

    // AVPlayer reports -1 for live sources whose timeline it cannot expose.
    expect(getPosition, contains('if (currentTime >= 0)'));
    expect(getPosition, contains('this.lastKnownTimeMs'));
    // A genuine live-window rewind must still reach Flutter.
    expect(getPosition, isNot(contains('Math.max')));
    expect(
      nativePlayer,
      contains('this.lastKnownTimeMs = -1;'),
    );
  });

  test('native emits a heartbeat and distinguishes cache duration from percent',
      () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();

    expect(nativePlayer, contains('sendPlaybackTime(timeMs: number)'));
    expect(nativePlayer, contains('this.sendPlaybackTime(time)'));
    expect(nativePlayer, contains('"playbackTime"'));
    expect(nativePlayer, contains('"cachedDuration"'));
    expect(nativePlayer, contains('"bufferingPercent"'));
    // A 0..100 percent must not be handed to video_player as milliseconds.
    expect(nativePlayer, contains('event.set("percent", bufferingPosition)'));
    // High-frequency telemetry must not queue up while Flutter is detached.
    expect(
      nativePlayer,
      contains("this.eventSink?.hasDelegate() !== true"),
    );
  });

  test('native stale guards cover the time and buffer callbacks', () {
    final nativePlayer = File(
      'third_party/video_player_ohos/ohos/src/main/ets/components/'
      'videoplayer/VideoPlayer.ets',
    ).readAsStringSync();
    final timeUpdate = RegExp(
      r'Events\.TIME_UPDATE, \(time: number\) => \{([\s\S]*?)\n    \}\);',
    ).firstMatch(nativePlayer)!.group(1)!;

    expect(
        timeUpdate, contains('this.disposed || this.avPlayer !== boundPlayer'));
    expect(timeUpdate, contains('this.lastKnownTimeMs = time;'));
  });

  test('plugin forwards heartbeat and cache telemetry on a side channel', () {
    final plugin = File(
      'third_party/video_player_ohos/lib/src/ohos_video_player.dart',
    ).readAsStringSync();

    expect(plugin, contains('class OhosPlaybackTelemetryEvent'));
    expect(plugin, contains('enum OhosPlaybackTelemetryKind'));
    expect(plugin, contains('playbackTelemetryEvents'));
    expect(plugin, contains("case 'playbackTime':"));
    expect(plugin, contains("case 'cachedDuration':"));
    expect(plugin, contains("case 'bufferingPercent':"));
  });

  test('OHOS health sample carries the native cache depth', () {
    final player = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();

    expect(player, contains('recordOhosDemuxerCacheDuration'));
    expect(player, contains('demuxerCacheSeconds: ohosCacheSeconds'));
  });

  test('OHOS degrade uses the evidence gate instead of pure edge counting', () {
    final room = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();

    expect(room, contains('_ohosDegradeEvidence.update('));
    expect(room, contains('_ohosDegradeEvidence.beginWarmup('));
    expect(room, contains('_ohosDegradeEvidence.reset()'));
    // Non-OHOS platforms must keep the original tracker.
    expect(room, contains('_autoQualityBufferTracker.update('));
  });

  test('OHOS healthy playback and stall checks fall back to the heartbeat', () {
    final room = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();

    expect(room, contains('_ohosHeartbeatLooksAlive(now)'));
    expect(room, contains('updateOhosTelemetryForGeneration'));
    expect(room, contains('_ohosLastHeartbeatAt = null;'));
    expect(
      room,
      isNot(contains('_lastOhosPlaybackPosition <= Duration.zero')),
    );
  });

  test('a frozen timeline with live heartbeats is not a stall', () {
    final startedAt = DateTime(2026, 7, 14, 12);
    final value = _value(
      position: const Duration(seconds: 30),
      playing: true,
    );

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: startedAt.add(const Duration(minutes: 5)),
        bufferingSince: null,
        lastProgressAt: startedAt,
        hasObservedProgress: false,
        lastHeartbeatAt: startedAt.add(const Duration(minutes: 5)),
        hasObservedHeartbeat: true,
        monitoringSince: startedAt,
      ),
      isNull,
    );
  });

  test('a silent heartbeat is a stall once the timeline is unavailable', () {
    final startedAt = DateTime(2026, 7, 14, 12);
    final value = _value(
      position: const Duration(seconds: 30),
      playing: true,
    );

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: startedAt.add(const Duration(seconds: 40)),
        bufferingSince: null,
        lastProgressAt: startedAt,
        hasObservedProgress: false,
        lastHeartbeatAt: startedAt.add(const Duration(seconds: 30)),
        hasObservedHeartbeat: true,
        monitoringSince: startedAt,
      ),
      OhosPlaybackHealthIssue.playbackStall,
    );
  });

  test('an advancing timeline outranks a silent heartbeat', () {
    final progressedAt = DateTime(2026, 7, 14, 12);
    final value = _value(
      position: const Duration(seconds: 30),
      playing: true,
    );

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: progressedAt.add(const Duration(seconds: 5)),
        bufferingSince: null,
        lastProgressAt: progressedAt,
        hasObservedProgress: true,
        lastHeartbeatAt: progressedAt.subtract(const Duration(minutes: 2)),
        hasObservedHeartbeat: true,
        monitoringSince: progressedAt.subtract(const Duration(minutes: 3)),
      ),
      isNull,
    );
  });

  test('no timeline and no heartbeat reports unobservable, never a stall', () {
    final startedAt = DateTime(2026, 7, 14, 12);
    final value = _value(
      position: Duration.zero,
      playing: true,
    );

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: startedAt.add(const Duration(seconds: 19)),
        bufferingSince: null,
        lastProgressAt: startedAt,
        hasObservedProgress: false,
        monitoringSince: startedAt,
      ),
      isNull,
    );
    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: startedAt.add(const Duration(minutes: 10)),
        bufferingSince: null,
        lastProgressAt: startedAt,
        hasObservedProgress: false,
        monitoringSince: startedAt,
      ),
      OhosPlaybackHealthIssue.playbackUnobservable,
    );
  });

  test('buffering timeout still fires without any liveness signal', () {
    final startedAt = DateTime(2026, 7, 14, 12);
    final value = _value(position: Duration.zero, buffering: true);

    expect(
      detectOhosPlaybackHealthIssue(
        value: value,
        now: startedAt.add(const Duration(seconds: 8)),
        bufferingSince: startedAt,
        lastProgressAt: startedAt,
        hasObservedProgress: false,
        monitoringSince: startedAt,
      ),
      OhosPlaybackHealthIssue.bufferingTimeout,
    );
  });

  test('treats a live timeline rewind as fresh progress', () {
    expect(
      didOhosPlaybackTimelineProgress(
        current: const Duration(seconds: 1),
        previous: const Duration(seconds: 30),
      ),
      isTrue,
    );
    expect(
      didOhosPlaybackTimelineProgress(
        current: const Duration(seconds: 29),
        previous: const Duration(seconds: 30),
      ),
      isFalse,
    );
  });

  test('detects a native completion that stops at the duration', () {
    final previous = _value(
      position: const Duration(seconds: 59),
      duration: const Duration(seconds: 60),
      playing: true,
    );
    final current = _value(
      position: const Duration(seconds: 60),
      duration: const Duration(seconds: 60),
    );

    expect(
      looksLikeOhosPlaybackCompleted(
        current: current,
        previous: previous,
      ),
      isTrue,
    );
  });

  test('does not treat a live timeline rewind as completion', () {
    final previous = _value(
      position: const Duration(seconds: 24),
      playing: true,
    );
    final current = _value(position: Duration.zero);

    expect(
      looksLikeOhosPlaybackCompleted(
        current: current,
        previous: previous,
      ),
      isFalse,
    );
  });

  test('does not treat an ordinary pause as completion', () {
    final previous = _value(
      position: const Duration(seconds: 24),
      playing: true,
    );
    final current = _value(position: const Duration(seconds: 24));

    expect(
      looksLikeOhosPlaybackCompleted(
        current: current,
        previous: previous,
      ),
      isFalse,
    );
  });

  test(
    'the heuristic cannot see the fork\'s real completion sequence',
    () {
      // video_player 的 completed 处理是 pause().then(seekTo(duration))，即两次
      // 独立 notifyListeners：先只改 isPlaying，再把 position 推到 duration。
      // 真机上完成时观察到的就是这两帧，而两帧都不满足启发式，所以鸿蒙的
      // onCompleted→mediaEnd 恢复链永远不会触发。这条测试锁住该行为，防止有人
      // 再把它当成唯一的完成判定。
      final playing = _value(
        position: const Duration(seconds: 41),
        duration: const Duration(seconds: 60),
        playing: true,
      );
      final afterPause = _value(
        position: const Duration(seconds: 41),
        duration: const Duration(seconds: 60),
      );
      final afterSeek = _value(
        position: const Duration(seconds: 60),
        duration: const Duration(seconds: 60),
      );

      expect(
        looksLikeOhosPlaybackCompleted(
          current: afterPause,
          previous: playing,
        ),
        isFalse,
        reason: '暂停那一帧 position 还没到 duration',
      );
      expect(
        looksLikeOhosPlaybackCompleted(
          current: afterSeek,
          previous: afterPause,
        ),
        isFalse,
        reason: 'seek 那一帧 previous.isPlaying 已经是 false',
      );
    },
  );

  test('native end-of-stream and completed state drive the recovery path', () {
    expect(
      isOhosNativeCompletionEvent(
        const ohos_plugin.OhosPlaybackTelemetryEvent(
          kind: ohos_plugin.OhosPlaybackTelemetryKind.nativeEndOfStream,
          textureId: 2,
          detail: 'state=completed',
        ),
      ),
      isTrue,
    );
    expect(
      isOhosNativeCompletionEvent(
        const ohos_plugin.OhosPlaybackTelemetryEvent(
          kind: ohos_plugin.OhosPlaybackTelemetryKind.nativeState,
          textureId: 2,
          detail: 'completed(prepared=true frame=true gen=2)',
        ),
      ),
      isTrue,
    );
    // 其余原生状态不得被当成完成，否则正常播放会被误判成断流。
    for (final detail in const [
      'playing(prepared=true frame=true gen=2)',
      'paused(prepared=true frame=true gen=2)',
      'prepared(prepared=false frame=false gen=2)',
      'stopped(prepared=true frame=true gen=2)',
    ]) {
      expect(
        isOhosNativeCompletionEvent(
          ohos_plugin.OhosPlaybackTelemetryEvent(
            kind: ohos_plugin.OhosPlaybackTelemetryKind.nativeState,
            textureId: 2,
            detail: detail,
          ),
        ),
        isFalse,
        reason: detail,
      );
    }
    expect(
      isOhosNativeCompletionEvent(
        const ohos_plugin.OhosPlaybackTelemetryEvent(
          kind: ohos_plugin.OhosPlaybackTelemetryKind.playbackTime,
          textureId: 2,
        ),
      ),
      isFalse,
    );
  });

  test('foreground recovery refreshes expiring playback urls', () {
    final controller = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();
    // 仓库 HEAD 是 mixed EOL，正则里的换行必须同时容忍 CRLF，否则整段匹配不到。
    final recover = RegExp(
      r'Future<void> _recoverPlaybackAfterForeground\([\s\S]*?\r?\n  \}\r?\n',
    ).firstMatch(controller)!.group(0)!;

    // 鸿蒙分支的两处重建都要按站点决定是否刷新地址：斗鱼/虎牙/快手的 FLV 地址带
    // 会过期的鉴权参数，用后台期间拿到的旧地址重建，典型症状就是「新播放器刚起来
    // 就被服务端关掉」。
    expect(recover.contains('refreshUrls: false'), isFalse);
    expect(
      RegExp(r'refreshUrls: _shouldRefreshUrlsOnPlaybackRetry')
          .allMatches(recover)
          .length,
      greaterThanOrEqualTo(2),
    );
  });

  test('cache telemetry cannot masquerade as a native heartbeat', () {
    final player = File(
      'lib/modules/live_room/player/ohos_video_player.dart',
    ).readAsStringSync();

    // 缓存事件不带 heartbeatAt。否则"缓冲还在报深度"会被当成
    // "播放器还活着"，看门狗永远不开火。
    expect(player, contains('heartbeatAt: _lastHeartbeatAt,'));
    expect(player, isNot(contains('heartbeatAt: _lastHeartbeatAt ?? now')));
    expect(player, contains('final DateTime? heartbeatAt;'));

    final controller = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();
    final start = controller.indexOf(
      'void updateOhosTelemetryForGeneration(',
    );
    final end = controller.indexOf(
      'void updateOhosVideoStateForGeneration(',
      start,
    );
    final method = controller.substring(start, end);

    expect(start, greaterThanOrEqualTo(0));
    expect(method, contains('final heartbeatAt = telemetry.heartbeatAt;'));
    expect(method, contains('if (heartbeatAt != null)'));
    // 心跳缺失时不得把 _ohosLastHeartbeatAt 写成 null 之外的值。
    final heartbeatAssignment = method.indexOf(
      '_ohosLastHeartbeatAt = heartbeatAt;',
    );
    final nullCheck = method.indexOf('if (heartbeatAt != null)');
    expect(heartbeatAssignment, greaterThan(nullCheck));
  });

  test('OHOS reconnects settle on a native playback confirmation', () {
    final controller = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();

    // 三条确认路径：initialized/首帧、首帧回调、心跳兜底。
    expect(
      '_confirmOhosReconnect('.allMatches(controller).length,
      greaterThanOrEqualTo(4),
    );
    // 超时兜底必须存在，否则确认信号不来时这次重连会被静默丢掉。
    expect(controller, contains('flushIfExpired('));
    // 换房与销毁都要清掉待确认记录与超时定时器。
    expect(
      '_ohosReconnectConfirmation.reset();'.allMatches(controller).length,
      2,
    );
    expect(
      '_ohosReconnectConfirmationTimer?.cancel();'
          .allMatches(controller)
          .length,
      greaterThanOrEqualTo(3),
    );
    // 两处重开记账点都不再按平台跳过。
    expect(
        controller, isNot(contains('recordedReason != null && !Utils.isOhos')));
    expect(
      controller,
      isNot(contains('!Utils.isOhos &&\n          automaticReconnectReason')),
    );
  });

  test('endpoint reachability reuses the diagnose probe and expires', () {
    final player = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();

    // 复用自动诊断已付出的探测，不新开探测循环：健康采样是每秒一次，
    // 一次探测最坏要几秒。
    expect(
      'NetworkDiagnoseService.diagnosePlaybackUrl('.allMatches(player).length,
      1,
    );
    expect(player, contains('recordPlaybackEndpointReachable('));
    expect(player, contains('playbackResult.lost < playbackResult.samples'));
    // 结论有有效期，且与探测冷却对齐：一个过期的"不可达"会压制评估器的
    // catchupCacheDrain 归因，窗口越长误判机会越大。
    expect(
      player,
      contains('endpointReachabilityTtl = Duration(seconds: 30)'),
    );
    expect(player, contains('resetPlaybackEndpointReachable();'));
  });

  test('only recorded sources get native looping, and only on OHOS', () {
    final controller = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();
    final page =
        File('lib/modules/live_room/live_room_page.dart').readAsStringSync();
    final player = File(
      'lib/modules/live_room/player/ohos_video_player.dart',
    ).readAsStringSync();
    final native = File(
      'third_party/video_player_ohos/ohos/src/main/ets/'
      'components/videoplayer/VideoPlayer.ets',
    ).readAsStringSync();

    // 门控放在 Dart：SDK 说 loop "not supported in live mode"，而原生 setLooping
    // 的 duration>0 守卫在 isLooping=true 时恒真，挡不住直播源。
    expect(controller, contains('bool get ohosLoopRecordSource =>'));
    expect(
      controller,
      contains('Utils.isOhos && (detail.value?.isRecord ?? false)'),
    );
    expect(page, contains('loopPlayback: controller.ohosLoopRecordSource,'));
    expect(player, contains('if (widget.loopPlayback) {'));
    expect(player, contains('await controller.setLooping(true);'));
    // 循环时原生自己回到开头继续放；再上报完成会让恢复链去拆正在放的播放器。
    expect(native, contains('if (!this.loop) {'));
    expect(native, contains('this.sendCompleted();'));
  });

  test('background completion defers recovery instead of rebuilding silently',
      () {
    final controller = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();

    // 后台新建的 AVPlayer 起不了声，所以完成/错误信号在后台到达时只记账不动作。
    expect(
      controller,
      contains('if (_deferOhosRecoveryToForeground("播放结束")) {'),
    );
    expect(
      controller,
      contains('if (_deferOhosRecoveryToForeground("播放失败")) {'),
    );
    expect(
      controller,
      contains('if (!Utils.isOhos || !isBackground) {'),
    );
    // 守卫必须在 super 之前：super 会关常亮并停后台播放服务，正是续播需要的。
    expect(
      controller.indexOf('_deferOhosRecoveryToForeground("播放结束")'),
      lessThan(controller.indexOf('super.mediaEnd();')),
    );
    expect(
      controller.indexOf('_deferOhosRecoveryToForeground("播放失败")'),
      lessThan(controller.indexOf('super.mediaError(error);')),
    );
    // 被延后的动作要在 resumed 时无条件补做一次（那时播放器可能已经停在 completed，
    // 既不在播放也没在缓冲，常规恢复条件都判不出来）。
    expect(controller, contains('forceOhos: deferredOhosRecovery,'));
    expect(controller, contains('bool forceOhos = false,'));
    expect(controller, contains('(!forceOhos && ohosWasPlaying != true) ||'));
  });
}
