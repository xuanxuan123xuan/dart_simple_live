import {
  Any,
  EventChannel,
  EventSink,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  StreamHandler
} from '@ohos/flutter_ohos';
import { common, WantAgent, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { avSession } from '@kit.AVSessionKit';
import { hilog, hiAppEvent } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';

const CHANNEL_NAME = 'simple_live/background_playback';
const EVENT_CHANNEL_NAME = 'simple_live/background_playback/events';
const BUNDLE_NAME = 'com.simplelive.app';
const ABILITY_NAME = 'EntryAbility';
/**
 * Tag for all log output of this plugin.
 *
 * Chosen so that a field investigation of "killed after playing in the background for a
 * while" can be pulled out of the device log with one command:
 * `hdc shell "hilog -x -e SimpleLiveBgTask"`
 */
const LOG_TAG = 'SimpleLiveBgTask';
/**
 * APP_KILLED subscription name: the official docs limit it to 32 characters, starting with a
 * letter and ending with a letter or digit.
 */
const KILL_WATCHER_NAME = 'simpleLiveKillWatch';
/**
 * How long to wait before re-requesting a continuous task the system took back.
 *
 * The official app control design guide (bgtask-design-formula) forbids re-requesting a
 * continuous task immediately after the system cancelled or suspended it; the worst
 * published consequence is a permanent ban on that continuous task type. So this is a
 * delay plus a bounded number of retries rather than an immediate retry: 20 seconds spans
 * one round of the system's control check, and three attempts keep it from turning into a
 * retry loop.
 */
const REASSERT_DELAY_MS = 20000;
/**
 * See `REASSERT_DELAY_MS`: how many automatic re-requests one cancellation may spend; beyond
 * this the Dart heartbeat takes over.
 */
const REASSERT_MAX_ATTEMPTS = 3;
/**
 * Value passed as `TriggerCondition.timeOut` for the APP_KILLED watcher.
 *
 * The unit of this field is not milliseconds: the official declaration says "in unit of
 * 30s", so 1 means 30 seconds. 1 is used rather than a larger value because the goal is
 * to hand the previous kill reason to Dart on the very next start; the trigger condition
 * is already `row: 1` (report as soon as one event is stored), so timeOut only acts as a
 * fallback polling interval.
 */
const KILL_WATCH_TIMEOUT_UNITS_30S = 1;

/**
 * One complete record of "the system touched the continuous task", forwarded to Dart as
 * it is.
 *
 * Every event deliberately carries both a readable text and the raw number: the card and
 * the danmaku hint use the text, the logs keep the number so it can be matched against the
 * official enum definitions.
 */
export interface OhosTaskInterrupt {
  /**
   * 'cancel' = the task was revoked; 'suspend' = suspended by the system, which may resume
   * automatically.
   */
  kind: string;
  /** Raw reason number: cancel uses ContinuousTaskCancelReason, suspend uses SuspendReason. */
  reason: number;
  /** Enum name of the reason, for cross-checking against the official docs. */
  reasonName: string;
  /** Readable explanation (Chinese, safe to display to the user). */
  reasonText: string;
  /** Id of the revoked or suspended task; 0 = the system did not provide one. */
  taskId: number;
  /** suspend only: true = currently in the suspended state. */
  suspended: boolean;
  /** Text attached by the system (suspendMessage.message); empty string when absent. */
  message: string;
  /**
   * Whether this plugin believed the task was running at that moment; true together with cancel
   * means the local flag was lying, which is the dangerous case.
   */
  wasRunning: boolean;
}

/**
 * Facts about the previous process being killed by the system (APP_KILLED), forwarded to Dart
 * during the current start.
 */
export interface OhosKillRecord {
  /** APP_KILLED reason, for example 'LowMemoryKill' or 'IllegalAudioRendererBySuspend'. */
  reason: string;
  /**
   * exit_msg from the structured exit detail available since API 26; empty string when absent.
   */
  exitMessage: string;
  /** Event timestamp in milliseconds; 0 = the system did not provide one. */
  eventTime: number;
  /** Foreground state at kill time: -1 unknown, 0 background, 1 foreground. */
  foreground: number;
  /** RSS in KB at kill time; 0 = the system did not provide one. */
  killRssKb: number;
  /** PSS in KB at kill time; 0 = the system did not provide one. */
  killPssKb: number;
}

/**
 * Shape of the APP_KILLED params object: every field is optional in the official docs, so each
 * one is read individually with a type check.
 */
interface OhosKillEventParams {
  reason?: string;
  time?: number;
  foreground?: number;
  bundle_version?: string;
  last_exit_detail_info?: string;
  kill_reason?: string;
  rss?: number;
  pss?: number;
}

/**
 * Integration point for the continuous task and the system playback center, which is
 * also what puts the live view window on screen.
 *
 * Huawei's live view documentation says that only
 * AVSession Kit (audio/video playback service) and Call Service Kit are picked up
 * automatically. The event enumeration of Live View Kit contains only fifteen delivery,
 * taxi, flight and similar scenarios, none of them audio/video, and the live view service right
 * has to be applied for in advance, without which startLiveView fails with 1003500005. This app
 * therefore does not use Live View Kit and only fills AVSession completely: the thumbnail,
 * title, progress bar, speed and skip controls, together with the expand animation, are
 * drawn by the system, and the progress is advanced by the system from position.
 *
 * The official background playback guide adds that a session of type video defaults to
 * DISABLE_BACKGROUND_PLAY, so with the wrong value no live view window appears after the
 * app goes to the background.
 *
 * This file also keeps track of what the system does to the continuous task:
 * 1. The `ContinuousTaskNotification` returned by `startBackgroundRunning` is stored.
 *    Without `continuousTaskId` there is no way to stop this exact task, and no way to
 *    check with `getAllContinuousTasks` whether the task still exists.
 * 2. `on('continuousTaskCancel')` and `on('continuousTaskSuspend')` are subscribed. When
 *    the system revokes the task because audioPlayback was requested without valid audio
 *    playback or without AVSession, and freezes the process, an unsubscribed plugin leaves
 *    `this.running` at true. Dart's `BackgroundPlaybackService._running` then stays true
 *    too, and every later `start()` is rejected by its own `if (_running) return;`, so the
 *    situation never recovers on its own. This matches the reported symptom "audio stops
 *    after a while in the background and only comes back when the live room is opened
 *    again".
 * 3. The HiAppEvent `APP_KILLED` listener is subscribed. Without it the kill reason stays
 *    invisible to the app, and the two most common reasons - low memory kill versus an
 *    illegal audio renderer - require opposite fixes. The reason is pushed to Dart on the
 *    next start so it reaches the log.
 */
export default class OhosBackgroundPlaybackPlugin implements FlutterPlugin, MethodCallHandler {
  private channel?: MethodChannel;
  private context: common.UIAbilityContext;
  private session?: avSession.AVSession;
  private running: boolean = false;
  private siteId: string = '';
  private roomId: string = '';
  /**
   * Continuous task id returned by the system; 0 = no active task. See item 1 of the class
   * comment.
   */
  private continuousTaskId: number = 0;
  /**
   * Event channel that pushes "the system touched the continuous task" and "why the previous
   * process was killed" to Dart.
   */
  private eventChannel?: EventChannel;
  private eventStreamHandler?: OhosTaskStreamHandler;
  private eventSink?: EventSink;
  /**
   * APP_KILLED is subscribed once per process, so rebuilding the plugin with a new engine does
   * not add a second listener.
   */
  private static killWatchInstalled: boolean = false;
  /**
   * The cancel and suspend callbacks are kept in fields: `off()` only removes the exact
   * same reference.
   */
  private onCancelCallback?: (info: backgroundTaskManager.ContinuousTaskCancelInfo) => void;
  private onSuspendCallback?: (info: backgroundTaskManager.ContinuousTaskSuspendInfo) => void;
  /** Whether the task is currently suspended by the system and has not resumed yet. */
  private suspendActive: boolean = false;
  /** How many automatic re-requests the current cancellation has already spent. */
  private reassertAttempts: number = 0;
  private reassertTimer?: number;
  /**
   * Whether the last playback state pushed to the playback center was PLAY.
   *
   * Precondition for an automatic re-request: re-requesting is only legitimate while audio
   * really is playing, otherwise it is exactly the "task requested but nothing playing"
   * case the docs forbid. Dart pushes PLAY or PAUSE on every state change, which is what
   * updates this flag.
   */
  private lastKnownPlaying: boolean = false;
  /**
   * How many times the task has been revoked in total; reported to Dart with `status` so the
   * logs show the trend.
   */
  private cancelCount: number = 0;
  /**
   * Mirrors the "background playback" switch on the Dart side.
   *
   * It is only sent to the system when it has to disable background playback explicitly;
   * see the comment in `applyBackgroundPlayMode`.
   */
  private backgroundPlayEnabled: boolean = true;
  /**
   * Whether a background play mode was already sent to the system, which decides whether a
   * flipped switch needs a follow-up call.
   */
  private backgroundPlayModeApplied: boolean = false;
  /**
   * Signature of the playback state last actually sent to the system.
   *
   * The official basic playback control docs say that an app does not have to update
   * AVPlaybackState with the current position continuously: the playback center computes
   * the progress itself, and AVPlaybackState only needs to be updated when the playback
   * state, the position or the speed changes. The FAQ has a separate section about the
   * progress bar jumping back and flickering. So the content is deduplicated here, and an
   * unchanged state is not sent at all.
   */
  private lastPushedStateSignature: string = '';
  /**
   * Whether the progress commands (plus or minus 15 seconds) are currently registered on
   * the session.
   *
   * Live streams have no duration, so they are not registered (see the reason in the
   * `ensureSession` comment); recorded or replay rooms register them once a duration is
   * known and unregister again when returning to a live stream.
   */
  private progressCommandsRegistered: boolean = false;
  /**
   * setAVPlaybackState overwrites the whole object, so the fields are merged locally and sent
   * together.
   */
  private playbackState: avSession.AVPlaybackState = {
    state: avSession.PlaybackState.PLAYBACK_STATE_INITIAL
  };
  private metadata: avSession.AVMetadata = {
    assetId: 'simple_live_current_room',
    title: 'Simple Live',
    artist: '直播播放',
    album: 'Simple Live'
  };

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'OhosBackgroundPlaybackPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), CHANNEL_NAME);
    this.channel.setMethodCallHandler(this);
    // The event channel only flows one way (system -> Dart); Dart just listens and never
    // configures, so the args are ignored.
    const handler = new OhosTaskStreamHandler(
      (sink: EventSink) => {
        this.eventSink = sink;
        // Report the current state once right after Dart attaches its listener: it needs to know
        // whether it is running without a continuous task.
        this.emitStatus();
      },
      () => {
        this.eventSink = undefined;
      }
    );
    this.eventStreamHandler = handler;
    this.eventChannel = new EventChannel(binding.getBinaryMessenger(), EVENT_CHANNEL_NAME);
    this.eventChannel.setStreamHandler(handler);
    this.watchTaskCancellation();
    this.watchProcessKill();
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = undefined;
    this.eventSink = undefined;
    this.eventChannel = undefined;
    this.eventStreamHandler = undefined;
    this.clearReassertTimer();
    this.unwatchTaskCancellation();
    this.releaseResources().catch((_error: Error) => {});
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'start') {
      this.start(result);
      return;
    }
    if (call.method === 'stop') {
      this.stop(result);
      return;
    }
    if (call.method === 'updateMetadata') {
      this.updateMetadata(call, result);
      return;
    }
    if (call.method === 'setPlaybackState') {
      this.setPlaybackState(call, result);
      return;
    }
    if (call.method === 'setBackgroundPlayEnabled') {
      this.setBackgroundPlayEnabled(call, result);
      return;
    }
    if (call.method === 'status') {
      this.status(result);
      return;
    }
    if (call.method === 'verifyTask') {
      this.verifyTask(result);
      return;
    }
    if (call.method === 'release') {
      this.release(result);
      return;
    }
    result.notImplemented();
  }

  private log(message: string): void {
    // hilog.info instead of console.log: console.* is stripped in release builds by default,
    // and the whole point of these logs is that they survive into a device log after a failure.
    hilog.info(0x0000, LOG_TAG, '%{public}s', message);
  }

  // Section: watching what the system does to the continuous task

  /**
   * Subscribes to the cancellation and suspension of the continuous task.
   *
   * The three `continuousTaskCancel` reasons that matter here are all defined in
   * `ContinuousTaskCancelReason` (present since API 15, although the SDK comments label
   * them "reserved"):
   * - 5 AUDIO_PLAYBACK_NOT_USE_AVSESSION: task requested without AVSession attached;
   * - 6 AUDIO_PLAYBACK_NOT_RUNNING: task requested but nothing is actually playing;
   * - 11 USE_ILLEGALLY: wrong type, for example an audio/video task while only using location.
   * The official audio FAQ puts it more directly: when the system finds the app is not
   * actually playing valid audio (the stream is muted, the data is empty, or the player is
   * paused), it treats the continuous task as not matching real business and cancels the
   * task while freezing the app process. So a cancel is not only a signal to re-request; it
   * is also a signal that the process is on borrowed time, and the local state has to fall
   * back to the truth immediately.
   */
  private watchTaskCancellation(): void {
    try {
      const onCancel = (info: backgroundTaskManager.ContinuousTaskCancelInfo) => {
        this.handleTaskCancel(info);
      };
      const onSuspend = (info: backgroundTaskManager.ContinuousTaskSuspendInfo) => {
        this.handleTaskSuspend(info);
      };
      this.onCancelCallback = onCancel;
      this.onSuspendCallback = onSuspend;
      backgroundTaskManager.on('continuousTaskCancel', onCancel);
      backgroundTaskManager.on('continuousTaskSuspend', onSuspend);
    } catch (error) {
      // A failed subscription does not affect keep-alive itself, it only costs us the ability to
      // self-heal: log it instead of staying silent.
      this.log(`watchTaskCancellation failed: ${error}`);
    }
  }

  private unwatchTaskCancellation(): void {
    const onCancel = this.onCancelCallback;
    const onSuspend = this.onSuspendCallback;
    this.onCancelCallback = undefined;
    this.onSuspendCallback = undefined;
    try {
      if (onCancel !== undefined) {
        backgroundTaskManager.off('continuousTaskCancel', onCancel);
      }
      if (onSuspend !== undefined) {
        backgroundTaskManager.off('continuousTaskSuspend', onSuspend);
      }
    } catch (error) {
      this.log(`unwatchTaskCancellation failed: ${error}`);
    }
  }

  private handleTaskCancel(info: backgroundTaskManager.ContinuousTaskCancelInfo): void {
    const reason: number = info.reason as number;
    const taskId: number = info.id !== undefined ? info.id : 0;
    const wasRunning = this.running;
    this.cancelCount += 1;
    // Key fallback: once the local state falls back, the Dart-side `if (_running) return;` guard
    // no longer blocks a re-request.
    this.running = false;
    this.continuousTaskId = 0;
    this.suspendActive = false;
    this.log(
      `continuousTaskCancel reason=${reason}(${cancelReasonName(reason)}) id=${taskId} ` +
      `wasRunning=${wasRunning} count=${this.cancelCount}`
    );
    const event: OhosTaskInterrupt = {
      kind: 'cancel',
      reason: reason,
      reasonName: cancelReasonName(reason),
      reasonText: cancelReasonText(reason),
      taskId: taskId,
      suspended: false,
      message: '',
      wasRunning: wasRunning
    };
    this.emitInterrupt(event);
    // Revoked while audio is still playing: re-request after a delay, a limited number of times.
    // Once the audio stopped, never re-request - that is the official "task requested but nothing
    // playing" case, and retrying only makes the system apply stricter control.
    this.scheduleReassert(`cancel:${reason}`);
    // reason=5 means something is wrong on the session side: rebuild the session here as well,
    // otherwise the re-request gets revoked too.
    if (reason === 5) {
      this.retrySession();
    }
  }

  private handleTaskSuspend(info: backgroundTaskManager.ContinuousTaskSuspendInfo): void {
    const suspended: boolean = info.suspendState === true;
    const reason: number = info.suspendReason as number;
    this.suspendActive = suspended;
    const message: string = info.suspendMessage !== undefined && info.suspendMessage.message !== undefined
      ? info.suspendMessage.message
      : '';
    this.log(
      `continuousTaskSuspend suspended=${suspended} reason=${reason}(${suspendReasonName(reason)}) ` +
      `msg=${message} running=${this.running}`
    );
    const event: OhosTaskInterrupt = {
      kind: 'suspend',
      reason: reason,
      reasonName: suspendReasonName(reason),
      reasonText: suspendReasonText(reason),
      taskId: info.continuousTaskId !== undefined ? info.continuousTaskId : 0,
      suspended: suspended,
      message: message,
      wasRunning: this.running
    };
    this.emitInterrupt(event);
    // A suspension is not a cancellation: the task still exists, the system only paused its
    // scheduling. Stopping and re-requesting here would be a fresh request right after the system
    // took action, which is what the background control rules penalize. Two suspend reasons are
    // reported to Dart as a cue to throttle its periodic work: 12
    // SYSTEM_SUSPEND_SYSTEM_LOAD_WARNING (high system load) and 16
    // SYSTEM_SUSPEND_AUDIO_PLAYBACK_MUTE (the device has been muted for a while, reported since
    // API 26).
  }

  /**
   * Re-request after a delay: only scheduled when audio is still playing, the user has not
   * turned off background playback, and the retry budget for this cancellation is not used up.
   *
   * The 20 second delay plus at most 3 attempts balances the official rule "do not re-request
   * immediately" against not giving up silently. After the budget runs out there are no more
   * automatic attempts and the Dart-side 30 second keep-alive heartbeat takes over (see
   * `_ohosPanelKeepAlive` in `player_controller.dart`), so both sides do not hit the API at the
   * same time.
   */
  private scheduleReassert(source: string): void {
    if (this.running) return;
    if (!this.backgroundPlayEnabled) return;
    if (!this.lastKnownPlaying) {
      this.log(`reassert skipped (not playing) source=${source}`);
      return;
    }
    if (this.reassertAttempts >= REASSERT_MAX_ATTEMPTS) {
      this.log(`reassert budget exhausted source=${source}, leaving it to Dart keep-alive`);
      return;
    }
    if (this.reassertTimer !== undefined) return;
    this.reassertAttempts += 1;
    const attempt = this.reassertAttempts;
    this.reassertTimer = setTimeout(() => {
      this.reassertTimer = undefined;
      this.reassertFromNative(`retry#${attempt}`);
    }, REASSERT_DELAY_MS);
    this.log(`reassert scheduled in ${REASSERT_DELAY_MS}ms attempt=${attempt} source=${source}`);
  }

  private clearReassertTimer(): void {
    if (this.reassertTimer !== undefined) {
      clearTimeout(this.reassertTimer);
      this.reassertTimer = undefined;
    }
  }

  /** The recovery path reuses the body of start(), but without a Dart result to complete. */
  private reassertFromNative(source: string): void {
    if (this.running) return;
    if (!this.backgroundPlayEnabled || !this.lastKnownPlaying) return;
    this.log(`reasserting background task source=${source}`);
    this.start(OHOS_SILENT_RESULT);
    // On success start() resets reassertAttempts; on failure the counter is kept so the next
    // round continues from it.
  }

  /**
   * Subscribes to APP_KILLED and pushes "how the previous process died" to Dart during the
   * current start.
   *
   * The official docs state that APP_KILLED is a historical event of the previous run and is
   * only delivered on the next start, so the subscription has to be set up as early as
   * possible (this plugin attaches during configureFlutterEngine, which is early enough).
   * The two most telling groups of reasons: `LowMemoryKill` / `OomKiller` /
   * `RssThresholdKiller` mean memory pressure (shrink caches, reduce instances);
   * `IllegalAudioRendererBySuspend` means the audio/video keep-alive task was not valid (fix
   * the continuous task / AVSession); `CPUHighload` means the background load was too high.
   * These three need different fixes, so this report is what tells the cases apart.
   *
   * Both callbacks are attached, because APP_KILLED is delivered by condition:
   * - `onTrigger` (with `triggerCondition`) fires once enough events are stored or on timeout,
   * and historical events come through here;
   * - `onReceive` is the real-time callback; on some system versions system events arrive
   * through it as well.
   * Attaching only one of them risks the event never firing, and then the logs cannot tell
   * "not killed" apart from "killed but the event never arrived". Attaching both means either
   * delivery path is enough.
   */
  private watchProcessKill(): void {
    if (OhosBackgroundPlaybackPlugin.killWatchInstalled) {
      this.emitStatus();
      return;
    }
    try {
      const watcher: hiAppEvent.Watcher = {
        name: KILL_WATCHER_NAME,
        appEventFilters: [{
          domain: hiAppEvent.domain.OS,
          names: [hiAppEvent.event.APP_KILLED]
        }],
        // row=1: call back as soon as one event is stored, without waiting to collect more (the
        // goal is to know on the very next start).
        // The property is `timeOut` (capital O) and its unit is multiples of 30 seconds, not
        // milliseconds - 1 means 30s.
        triggerCondition: { row: 1, timeOut: KILL_WATCH_TIMEOUT_UNITS_30S },
        onTrigger: (_curRow: number, _curSize: number, holder: hiAppEvent.AppEventPackageHolder) => {
          this.drainKillPackages(holder, 'onTrigger');
        },
        onReceive: (_domain: string, appEventGroups: Array<hiAppEvent.AppEventGroup>) => {
          for (const group of appEventGroups) {
            for (const info of group.appEventInfos) {
              this.reportKill(info.params, 'onReceive');
            }
          }
        }
      };
      hiAppEvent.addWatcher(watcher);
      OhosBackgroundPlaybackPlugin.killWatchInstalled = true;
    } catch (error) {
      // A failed subscription only costs the historical kill reason, not keep-alive itself: just
      // log it.
      this.log(`watchProcessKill failed: ${error}`);
    }
  }

  /**
   * The packages held by the holder must be drained one by one with takeNext, otherwise the
   * remaining events in the same batch are never delivered.
   */
  private drainKillPackages(holder: hiAppEvent.AppEventPackageHolder, via: string): void {
    try {
      // Safety cap: if some system version leaves packageId set after takeNext, this still does
      // not spin the main thread dry.
      for (let guard = 0; guard < 16; guard += 1) {
        const pkg: hiAppEvent.AppEventPackage = holder.takeNext();
        if (pkg === undefined || pkg.packageId === undefined) return;
        const infos: Array<hiAppEvent.AppEventInfo> = pkg.appEventInfos !== undefined
          ? pkg.appEventInfos
          : [];
        for (const info of infos) {
          this.reportKill(info.params, via);
        }
      }
    } catch (error) {
      // Once everything is drained the official implementation throws to break the loop; that is
      // a normal end, so it is not logged at error level.
      this.log(`drainKillPackages done (${error})`);
    }
  }

  private reportKill(params: object, via: string): void {
    const record = parseKillRecord(params);
    this.log(
      `APP_KILLED via=${via} reason=${record.reason} fg=${record.foreground} ` +
      `time=${record.eventTime} rss=${record.killRssKb}KB pss=${record.killPssKb}KB ` +
      `exitMsg=${record.exitMessage}`
    );
    this.emitKillRecord(record);
  }

  // Section: reporting status to Dart

  private emit(event: Record<string, Object>): void {
    const sink = this.eventSink;
    if (sink === undefined) return;
    try {
      // StandardMessageCodec converts anything with `typeof value === 'object'` into a Map before
      // writing it, so a plain object literal crosses safely. ArkTS nevertheless requires
      // literals to have an explicit type, so everything goes over the channel as Record<string,
      // Object> rather than as an interface instance.
      sink.success(event);
    } catch (sendError) {
      this.log(`emit failed: ${sendError}`);
    }
  }

  /** Converts one cancellation or suspension into the cross-language payload. */
  private emitInterrupt(event: OhosTaskInterrupt): void {
    const payload: Record<string, Object> = {
      'type': 'taskInterrupt',
      'kind': event.kind,
      'reason': event.reason,
      'reasonName': event.reasonName,
      'reasonText': event.reasonText,
      'taskId': event.taskId,
      'suspended': event.suspended,
      'message': event.message,
      'wasRunning': event.wasRunning
    };
    this.emit(payload);
  }

  /** Converts the previous-kill facts into the cross-language payload. */
  private emitKillRecord(record: OhosKillRecord): void {
    const payload: Record<string, Object> = {
      'type': 'processKilled',
      'reason': record.reason,
      'exitMessage': record.exitMessage,
      'eventTime': record.eventTime,
      'foreground': record.foreground,
      'killRssKb': record.killRssKb,
      'killPssKb': record.killPssKb
    };
    this.emit(payload);
  }

  /**
   * Reports the current keep-alive state as it is; Dart uses it to decide whether to push
   * another start itself.
   */
  private emitStatus(): void {
    this.emit(this.statusPayload());
  }

  private statusPayload(): Record<string, Object> {
    const payload: Record<string, Object> = {
      'type': 'status',
      'running': this.running,
      'taskId': this.continuousTaskId,
      'suspended': this.suspendActive,
      'sessionAlive': this.session !== undefined,
      'cancelCount': this.cancelCount,
      'reassertAttempts': this.reassertAttempts,
      'playing': this.lastKnownPlaying,
      'enabled': this.backgroundPlayEnabled
    };
    return payload;
  }

  private status(result: MethodResult): void {
    result.success(this.statusPayload());
  }

  /**
   * Uses `getAllContinuousTasks` to compare "we believe the task is running" against "the
   * system actually has it".
   *
   * This is the only check that can disprove a lying running flag without a connected hdc
   * session. The Dart-side keep-alive heartbeat calls it periodically and re-sends start()
   * as soon as the two sides disagree.
   */
  private async verifyTask(result: MethodResult): Promise<void> {
    let count = -1;
    let audioTask = false;
    try {
      const tasks: backgroundTaskManager.ContinuousTaskInfo[] =
        await backgroundTaskManager.getAllContinuousTasks(this.context, true);
      count = tasks.length;
      for (const task of tasks) {
        // The field is `backgroundModes` (not bgMode), matching the SDK declaration verbatim.
        const modes: string[] = task.backgroundModes !== undefined ? task.backgroundModes : [];
        if (modes.indexOf('audioPlayback') >= 0) {
          audioTask = true;
        }
      }
    } catch (error) {
      this.log(`getAllContinuousTasks failed: ${error}`);
    }
    const consistent = this.running === audioTask;
    const payload: Record<string, Object> = {
      'running': this.running,
      'audioTaskPresent': audioTask,
      'taskCount': count,
      'consistent': consistent
    };
    if (!consistent) {
      this.log(`task drift detected running=${this.running} present=${audioTask} count=${count}`);
      // The system has no task left while the local flag still says running: fall back to the
      // truth, otherwise the state never self-heals.
      if (!audioTask && this.running) {
        this.running = false;
        this.continuousTaskId = 0;
        this.emitInterrupt(this.taskLostEvent());
      }
    }
    result.success(payload);
  }

  private taskLostEvent(): OhosTaskInterrupt {
    const event: OhosTaskInterrupt = {
      kind: 'cancel',
      reason: -1,
      reasonName: 'DRIFT_DETECTED',
      reasonText: '系统侧长时任务已消失（核对时才发现）',
      taskId: 0,
      suspended: false,
      message: '',
      wasRunning: true
    };
    return event;
  }

  // Section: playback center (live view window)

  /**
   * The progress bar, time labels and skip buttons on the playback center card are all
   * drawn and advanced by the system from AVMetadata.duration + AVPlaybackState.position;
   * the app only supplies the data.
   */
  private async setPlaybackState(call: MethodCall, result: MethodResult): Promise<void> {
    const playing: boolean = call.argument('playing');
    const rawPosition: number = call.argument('positionMs');
    const rawDuration: number = call.argument('durationMs');
    const rawBuffered: number = call.argument('bufferedMs');
    // `> 0` also filters out undefined, NaN and negative values, so no extra isFinite check is
    // needed.
    const positionMs: number = rawPosition > 0 ? rawPosition : 0;
    const durationMs: number = rawDuration > 0 ? rawDuration : 0;
    const bufferedMs: number = rawBuffered > 0 ? rawBuffered : 0;
    const position: avSession.PlaybackPosition = {
      elapsedTime: positionMs,
      updateTime: Date.now()
    };
    const next: avSession.AVPlaybackState = {
      state: playing
        ? avSession.PlaybackState.PLAYBACK_STATE_PLAY
        : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
      speed: playing ? 1 : 0,
      position: position
    };
    if (durationMs > 0) {
      next.duration = durationMs;
    }
    if (bufferedMs > 0) {
      next.bufferedTime = bufferedMs;
    }
    this.playbackState = next;
    // This playing flag is the only thing that makes an automatic re-request legitimate, so it is
    // recorded before the state is sent.
    const wasPlaying = this.lastKnownPlaying;
    this.lastKnownPlaying = playing;
    if (playing && !wasPlaying) {
      // Resuming playback is an explicitly allowed moment to re-request (the docs say to
      // re-request when playback resumes), so the possibly exhausted retry budget is reset here
      // and a new playback session gets the full three attempts.
      this.reassertAttempts = 0;
    }
    if (!playing) {
      // With the audio stopped there is no grounds left for a re-request, so any queued recovery
      // attempt is cancelled as well.
      this.clearReassertTimer();
    }
    // The time labels on the card only appear once a duration exists, so the duration is also
    // written into the metadata.
    if (durationMs > 0 && this.metadata.duration !== durationMs) {
      this.metadata.duration = durationMs;
      try {
        await this.session?.setAVMetadata(this.metadata);
      } catch (_error) {
      }
    }
    // Recorded or replay rooms have a duration, which is when the plus/minus 15 buttons actually
    // make sense: register them dynamically. For true live streams duration stays 0, so they
    // remain unregistered.
    await this.syncProgressCommands(durationMs > 0);
    try {
      await this.pushPlaybackState();
      result.success(null);
    } catch (error) {
      result.error('playback_state_failed', `${error}`, null);
    }
  }

  /**
   * Registers the plus/minus 15 commands only when a duration exists (recorded or replay
   * rooms), and unregisters them when returning to a live stream (duration = 0).
   *
   * Whether they are registered decides whether the card shows those two buttons at all, so
   * the decision has to wait until the duration is known. The docs also warn that each
   * command supports multiple callbacks and that an old callback that was not unregistered
   * before a new one is registered will fire together with it, so `progressCommandsRegistered`
   * guarantees registration happens exactly once.
   */
  private async syncProgressCommands(enabled: boolean): Promise<void> {
    const session = this.session;
    if (session === undefined) return;
    if (enabled === this.progressCommandsRegistered) return;
    try {
      if (enabled) {
        session.on('rewind', (time?: number) => this.channel?.invokeMethod('rewind', time ?? 0));
        session.on('fastForward', (time?: number) => this.channel?.invokeMethod('fastForward', time ?? 0));
      } else {
        session.off('rewind');
        session.off('fastForward');
      }
      this.progressCommandsRegistered = enabled;
    } catch (error) {
      console.warn(`syncProgressCommands(${enabled}) failed: ${error}`);
    }
  }

  /**
   * Sends the current playbackState to the system, but only when its content actually changed.
   *
   * The official basic playback control docs: an app does not have to set the progress
   * through AVPlaybackState in real time - the playback center computes progress itself, and
   * AVPlaybackState only needs updating when playback state, progress or speed changes. The
   * FAQ also has a section on the progress bar rewinding and flickering. So updates are
   * deduplicated by content signature: an unchanged value sends nothing, which avoids the
   * per-frame pushing the docs warn against and avoids contending for Binder with the system
   * while in the background.
   */
  private async pushPlaybackState(): Promise<void> {
    const state = this.playbackState;
    const elapsed: number = state.position !== undefined ? state.position.elapsedTime : 0;
    const duration: number = state.duration !== undefined ? state.duration : 0;
    const buffered: number = state.bufferedTime !== undefined ? state.bufferedTime : 0;
    const signature: string =
      `${state.state}|${state.speed}|${elapsed}|${duration}|${buffered}`;
    if (signature === this.lastPushedStateSignature) {
      return;
    }
    this.lastPushedStateSignature = signature;
    try {
      await this.session?.setAVPlaybackState(state);
    } catch (error) {
      // When sending fails the signature is cleared, so the next identical state still gets a
      // chance to be delivered.
      this.lastPushedStateSignature = '';
      throw error instanceof Error ? error : new Error(`${error}`);
    }
  }

  /**
   * Mirrors the "background playback" switch on the settings page: a video session does not
   * support background playback by default.
   */
  private async setBackgroundPlayEnabled(call: MethodCall, result: MethodResult): Promise<void> {
    const enabled: boolean = call.argument('enabled');
    this.backgroundPlayEnabled = enabled === true;
    if (!this.backgroundPlayEnabled) {
      // The user turned background playback off, so the recovery budget is withdrawn as well.
      this.clearReassertTimer();
    }
    try {
      await this.applyBackgroundPlayMode();
      result.success(null);
    } catch (error) {
      result.error('background_mode_failed', `${error}`, null);
    }
  }

  private async applyBackgroundPlayMode(): Promise<void> {
    if (this.session === undefined) return;
    // Measured on device: for a video session, explicitly setting ENABLE_BACKGROUND_PLAY hands
    // background playback control to the system, and the audio disappears right after the app
    // goes to background (without this call, background playback for the video session worked).
    // An audio session already defaults to ENABLE_BACKGROUND_PLAY, so nothing needs to be said to
    // enable it; DISABLE is only sent when the user turns off the in-app "background playback"
    // switch.
    if (this.backgroundPlayEnabled && !this.backgroundPlayModeApplied) {
      return;
    }
    await this.session.setBackgroundPlayMode(
      this.backgroundPlayEnabled
        ? avSession.BackgroundPlayMode.ENABLE_BACKGROUND_PLAY
        : avSession.BackgroundPlayMode.DISABLE_BACKGROUND_PLAY
    );
    this.backgroundPlayModeApplied = true;
  }

  private async ensureSession(): Promise<void> {
    if (this.session !== undefined) return;
    // Session type audio: every runnable official example creates an audio session, and an
    // audio session defaults to ENABLE_BACKGROUND_PLAY, so no explicit declaration is needed.
    // (On device, explicitly setting ENABLE on a video session made the audio disappear on
    // background; the official FAQ conversely recommends explicitly setting ENABLE for video
    // sessions, and the reason for that discrepancy is unconfirmed, so this code follows only
    // the measured behavior.)
    // The continuous task mode remains `audioPlayback` in module.json5 - table 1 of the
    // official continuous task docs states that this mode covers audio and video playback in
    // the background, which matches this app's "leave only sound in background" behavior.
    const session = await avSession.createAVSession(this.context, 'simple_live_playback', 'audio');
    // Hard prerequisites for the session to show up (official FAQ): at least one control command
    // must be registered, and activate() has to run only after the metadata and command
    // registrations are complete.
    session.on('play', () => this.channel?.invokeMethod('play', null));
    session.on('pause', () => this.channel?.invokeMethod('pause', null));
    // The progress commands (plus/minus 15) are deliberately not registered at first: the
    // official basic playback control docs allow omitting duration and progress controls when
    // in-app seeking is unsupported and no duration is available (such as live streaming), and
    // the AVSession usage guide says not to register a command the app does not support. True
    // live streams have no duration, and registering anyway would only add dead buttons to the
    // card. Recorded or replay rooms get them registered later via `syncProgressCommands`,
    // which matches the official guidance to unregister with session.off('fastForward') when a
    // registered command is temporarily unused.
    // The three steps below are nice to have: a failure in any of them must not tear the session
    // down - while the session itself lives, the playback center can still recover, and start()
    // now guarantees that session failures never affect the continuous task.
    try {
      await session.setAVMetadata(this.metadata);
    } catch (metaError) {
      console.warn(`setAVMetadata failed: ${metaError}`);
    }
    try {
      await session.setAVPlaybackState(this.playbackState);
    } catch (stateError) {
      console.warn(`setAVPlaybackState failed: ${stateError}`);
    }
    try {
      await session.activate();
      // The background play mode has to be set after activate: the official docs list a session
      // that is not ready yet as a trigger of error 6600102 "session does not exist".
      try {
        await this.applyBackgroundPlayMode();
      } catch (modeError) {
        console.warn(`setBackgroundPlayMode failed: ${modeError}`);
      }
    } catch (error) {
      // Only a failure of activate itself means the session is unusable: tear it down completely
      // instead of leaving a half-activated session behind.
      try {
        await session.deactivate();
      } catch (_error) {
      }
      try {
        await session.destroy();
      } catch (_error) {
      }
      // ArkTS only allows throwing Error values, so the caught value is normalized before
      // rethrowing.
      throw error instanceof Error ? error : new Error(`${error}`);
    }
    this.session = session;
    this.log('AVSession created and activated');
  }

  /**
   * Rebuilds a missing session.
   *
   * A session failure inside `start()` is only warned about (it must not take the continuous
   * task down with it), but if nothing retries afterwards the app stays in the state "has a
   * continuous task, has no playback center" - and the official response to exactly that
   * combination is to revoke the task with `SYSTEM_CANCEL_AUDIO_PLAYBACK_NOT_USE_AVSESSION`
   * (reason 5). So a cancellation with reason=5 must rebuild the session here, otherwise
   * every re-request gets revoked again.
   */
  private retrySession(): void {
    if (this.session !== undefined) {
      // A session object exists yet the system judged "no AVSession attached": it is in name
      // only, so destroy it and create a fresh one.
      const dead = this.session;
      this.session = undefined;
      this.progressCommandsRegistered = false;
      dead.destroy().catch((_error: Error) => {});
    }
    this.ensureSession().catch((error: Error) => {
      this.log(`retrySession failed: ${error}`);
    });
  }

  private async updateMetadata(call: MethodCall, result: MethodResult): Promise<void> {
    const assetId: string = call.argument('assetId');
    const siteId: string = call.argument('siteId');
    const roomId: string = call.argument('roomId');
    const title: string = call.argument('title');
    const artist: string = call.argument('artist');
    const album: string = call.argument('album');
    const artwork: string = call.argument('artwork');
    const metadata: avSession.AVMetadata = {
      assetId: assetId || 'simple_live_current_room',
      title: title || 'Simple Live',
      artist: artist || '直播播放',
      album: album || 'Simple Live'
    };
    if (artwork) {
      metadata.mediaImage = artwork;
    }
    // The live view card shows a subtitle and the official field for it is subtitle; in a live
    // room the artist slot already holds the streamer name, so it is reused instead of
    // maintaining two similar fields that can disagree.
    metadata.subtitle = artist || '直播播放';
    // setAVPlaybackState overwrites everything, so whenever the metadata changed the duration has
    // to be re-supplied with it, otherwise the next state update wipes duration and the card's
    // progress bar disappears.
    if (this.metadata.duration !== undefined) {
      metadata.duration = this.metadata.duration;
    }
    this.metadata = metadata;
    this.siteId = siteId || '';
    this.roomId = roomId || '';
    try {
      await this.session?.setAVMetadata(metadata);
      result.success(null);
      return;
    } catch (error) {
      // Failed metadata means the playback center card never appears (the official FAQ lists
      // "metadata not set or set failed"), and the cover image is the most likely failure:
      // `mediaImage` expects a uri or a PixelMap, while live sites serve their covers as remote
      // https URLs the system may decline to download on our behalf. So one retry without the
      // cover, which guarantees the title and subtitle still land in the session.
      console.warn(`setAVMetadata with artwork failed, retrying without it: ${error}`);
    }
    const safeMetadata: avSession.AVMetadata = {
      assetId: metadata.assetId,
      title: metadata.title,
      artist: metadata.artist,
      album: metadata.album,
      subtitle: metadata.subtitle
    };
    if (metadata.duration !== undefined) {
      safeMetadata.duration = metadata.duration;
    }
    this.metadata = safeMetadata;
    try {
      await this.session?.setAVMetadata(safeMetadata);
      result.success(null);
    } catch (retryError) {
      result.error('metadata_update_failed', `${retryError}`, null);
    }
  }

  private async start(result: MethodResult): Promise<void> {
    if (this.running) {
      result.success(null);
      return;
    }
    // The continuous task is the only thing keeping audio alive in the background; the live view
    // window is only its side display. The official continuous task guide requires both of them
    // for background media playback, and on device any session-side failure (activate 6600102,
    // rejected metadata,
    // ...) must not take the continuous task down: once a session exception bubbles into this
    // catch, `startBackgroundRunning` never runs and the symptom is "audio dies immediately on
    // background". So the session setup has its own try and the continuous task always gets its
    // chance to run.
    try {
      await this.ensureSession();
      this.playbackState = {
        state: avSession.PlaybackState.PLAYBACK_STATE_PLAY,
        speed: 1,
        position: this.playbackState.position,
        duration: this.metadata.duration,
        bufferedTime: this.playbackState.bufferedTime
      };
      this.lastKnownPlaying = true;
      await this.pushPlaybackState();
    } catch (sessionError) {
      console.warn(`AVSession unavailable, background task only: ${sessionError}`);
      this.log(`AVSession unavailable, background task only: ${sessionError}`);
    }
    try {
      const agentInfo: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: BUNDLE_NAME,
          abilityName: ABILITY_NAME,
          parameters: {
            roomId: this.roomId,
            siteId: this.siteId
          }
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 1207,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(agentInfo);
      const notification: backgroundTaskManager.ContinuousTaskNotification =
        await backgroundTaskManager.startBackgroundRunning(
          this.context,
          ['audioPlayback'],
          agent
        );
      // The return value must be kept: only with the task id can this exact task be stopped
      // through stopBackgroundRunning(context, continuousTaskId), or checked against
      // getAllContinuousTasks.
      this.continuousTaskId = notification.continuousTaskId !== undefined
        ? notification.continuousTaskId
        : 0;
      this.running = true;
      this.suspendActive = false;
      this.reassertAttempts = 0;
      this.clearReassertTimer();
      this.log(`startBackgroundRunning ok taskId=${this.continuousTaskId} playing=${this.lastKnownPlaying}`);
      this.emitStatus();
      result.success(null);
    } catch (error) {
      const businessError = error as BusinessError;
      const code: number = businessError.code !== undefined ? businessError.code : 0;
      // 9800005 = "Continuous task verification failed"; the official error code table gives no
      // further breakdown. The continuous task guide covers what leads to it: the system checks
      // that the app really runs the service matching the requested type, the type has to be
      // declared under abilities/backgroundModes in module.json5, and before API 21 a UIAbility
      // can hold only one continuous task at a time. Logging the code verbatim keeps it apart
      // from generic failures such as "WantAgent unavailable" under background_start_failed.
      this.log(`startBackgroundRunning FAILED code=${code} error=${error}`);
      await this.releaseResources().catch((_error: Error) => {});
      result.error('background_start_failed', `${error}`, null);
    }
  }

  private async stop(result: MethodResult): Promise<void> {
    try {
      // The official discipline for continuous tasks is: request when playing, cancel when paused
      // or stopped, so cancelling here is correct.
      await this.stopBackgroundTask();
      this.lastKnownPlaying = false;
      this.clearReassertTimer();
      this.playbackState = {
        state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        speed: 0,
        position: this.playbackState.position,
        duration: this.metadata.duration,
        bufferedTime: this.playbackState.bufferedTime
      };
      // On device the background capsule is reclaimed shortly after the state becomes PAUSE,
      // which is the intended outcome here (playback finished or the user paused, so the card
      // should go away); do not report a false PLAY just to keep it on screen.
      await this.pushPlaybackState();
      result.success(null);
    } catch (error) {
      result.error('background_stop_failed', `${error}`, null);
    }
  }

  private async release(result: MethodResult): Promise<void> {
    try {
      await this.releaseResources();
      result.success(null);
    } catch (error) {
      result.error('background_release_failed', `${error}`, null);
    }
  }

  private async stopBackgroundTask(): Promise<void> {
    if (!this.running) return;
    const taskId = this.continuousTaskId;
    try {
      if (taskId > 0) {
        // Stop exactly our own task, so other task types on the same context are not stopped as a
        // side effect.
        await backgroundTaskManager.stopBackgroundRunning(this.context, taskId);
      } else {
        await backgroundTaskManager.stopBackgroundRunning(this.context);
      }
      this.log(`stopBackgroundRunning ok taskId=${taskId}`);
    } finally {
      this.running = false;
      this.continuousTaskId = 0;
    }
  }

  private async releaseResources(): Promise<void> {
    this.clearReassertTimer();
    await this.stopBackgroundTask();
    const session = this.session;
    this.session = undefined;
    this.progressCommandsRegistered = false;
    if (session === undefined) return;
    try {
      await session.setAVPlaybackState({
        state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        speed: 0
      });
    } catch (_error) {
    }
    try {
      await session.deactivate();
    } finally {
      await session.destroy();
    }
  }
}

/**
 * Handler shell for the EventChannel.
 *
 * ArkTS's `setStreamHandler` does not accept null (unlike the Android signature), so
 * detaching the listener is done by clearing the internal sink instead of passing null.
 */
class OhosTaskStreamHandler implements StreamHandler {
  private listenHandler: (sink: EventSink) => void;
  private cancelHandler: () => void;

  constructor(listenHandler: (sink: EventSink) => void, cancelHandler: () => void) {
    this.listenHandler = listenHandler;
    this.cancelHandler = cancelHandler;
  }

  onListen(_args: Any, events: EventSink): void {
    this.listenHandler(events);
  }

  onCancel(_args: Any): void {
    this.cancelHandler();
  }
}

/**
 * The recovery path reuses start(), but that path has no Dart result to answer.
 *
 * Written as an object literal rather than a class: the three members of `MethodResult`
 * are declared in the SDK as function-typed properties (`success: (result: Any) => void`)
 * rather than methods, so a literal matches the declaration most directly.
 */
const OHOS_SILENT_RESULT: MethodResult = {
  success: (_result: Any) => {
  },
  error: (_code: string, _message: string, _details: Any) => {
  },
  notImplemented: () => {
  }
};

/** `ContinuousTaskCancelReason` -> enum name, for cross-checking against the official docs. */
function cancelReasonName(reason: number): string {
  switch (reason) {
    case 1: return 'USER_CANCEL';
    case 2: return 'SYSTEM_CANCEL';
    case 3: return 'USER_CANCEL_REMOVE_NOTIFICATION';
    case 4: return 'SYSTEM_CANCEL_DATA_TRANSFER_LOW_SPEED';
    case 5: return 'SYSTEM_CANCEL_AUDIO_PLAYBACK_NOT_USE_AVSESSION';
    case 6: return 'SYSTEM_CANCEL_AUDIO_PLAYBACK_NOT_RUNNING';
    case 7: return 'SYSTEM_CANCEL_AUDIO_RECORDING_NOT_RUNNING';
    case 8: return 'SYSTEM_CANCEL_NOT_USE_LOCATION';
    case 9: return 'SYSTEM_CANCEL_NOT_USE_BLUETOOTH';
    case 10: return 'SYSTEM_CANCEL_NOT_USE_MULTI_DEVICE';
    case 11: return 'SYSTEM_CANCEL_USE_ILLEGALLY';
    default: return `UNKNOWN(${reason})`;
  }
}

/** `ContinuousTaskCancelReason` -> a readable text that is safe to display to the user. */
function cancelReasonText(reason: number): string {
  switch (reason) {
    case 3: return '后台常驻通知被划掉，系统随之停止了后台播放';
    case 5: return '系统认为未接入播控中心，已停止后台播放';
    case 6: return '系统认为没有在真实播放，已停止后台播放';
    case 11: return '系统认为后台任务类型使用不当，已停止后台播放';
    default: return `后台任务已被系统撤回（原因码 ${reason}）`;
  }
}

/** `ContinuousTaskSuspendReason` -> enum name. */
function suspendReasonName(reason: number): string {
  switch (reason) {
    case 4: return 'SYSTEM_SUSPEND_DATA_TRANSFER_LOW_SPEED';
    case 5: return 'SYSTEM_SUSPEND_AUDIO_PLAYBACK_NOT_USE_AVSESSION';
    case 6: return 'SYSTEM_SUSPEND_AUDIO_PLAYBACK_NOT_RUNNING';
    case 7: return 'SYSTEM_SUSPEND_AUDIO_RECORDING_NOT_RUNNING';
    case 11: return 'SYSTEM_SUSPEND_USED_ILLEGALLY';
    case 12: return 'SYSTEM_SUSPEND_SYSTEM_LOAD_WARNING';
    case 16: return 'SYSTEM_SUSPEND_AUDIO_PLAYBACK_MUTE';
    case 19: return 'SYSTEM_SUSPEND_USER_UNAUTHORIZED';
    default: return `UNKNOWN(${reason})`;
  }
}

/** `ContinuousTaskSuspendReason` -> a readable text safe to display to the user. */
function suspendReasonText(reason: number): string {
  switch (reason) {
    case 12: return '系统负载偏高，后台任务被临时挂起';
    case 16: return '系统检测到音频静音，后台任务被临时挂起';
    case 6: return '系统认为没有在真实播放，后台任务被临时挂起';
    default: return `后台任务被系统挂起（原因码 ${reason}）`;
  }
}

/**
 * Reads the APP_KILLED `params` (typed object in the official docs) field by field, each
 * with its own type check.
 *
 * No wholesale JSON.parse: `last_exit_detail_info` only exists since API 26, so not finding
 * it on lower versions is normal, and no missing field may take the reason down with it.
 */
function parseKillRecord(params: object): OhosKillRecord {
  const record: OhosKillRecord = {
    reason: 'unknown',
    exitMessage: '',
    eventTime: 0,
    foreground: -1,
    killRssKb: 0,
    killPssKb: 0
  };
  if (params === undefined || params === null) {
    return record;
  }
  let parsed: OhosKillEventParams;
  try {
    parsed = params as OhosKillEventParams;
  } catch (_error) {
    return record;
  }
  if (typeof parsed.reason === 'string' && parsed.reason.length > 0) {
    record.reason = parsed.reason;
  }
  if (typeof parsed.time === 'number') {
    record.eventTime = parsed.time;
  }
  if (typeof parsed.foreground === 'number') {
    record.foreground = parsed.foreground;
  }
  if (typeof parsed.rss === 'number') {
    record.killRssKb = parsed.rss;
  }
  if (typeof parsed.pss === 'number') {
    record.killPssKb = parsed.pss;
  }
  if (typeof parsed.last_exit_detail_info === 'string' && parsed.last_exit_detail_info.length > 0) {
    // This is a JSON string available since API 26, shaped like
    // {"exit_msg":"...","kill_reason":"..."}. exit_msg is the most useful part, so it is sliced
    // out as a substring; a failed parse then cannot take the other fields down with it.
    record.exitMessage = extractExitMessage(parsed.last_exit_detail_info);
    if (record.reason === 'unknown') {
      const killReason = extractJsonString(parsed.last_exit_detail_info, 'kill_reason');
      if (killReason.length > 0) {
        record.reason = killReason;
      }
    }
  }
  return record;
}

/**
 * Slices `"exit_msg":"..."` out of the JSON string; JSON.parse is avoided so a truncated string
 * still yields the field.
 */
function extractExitMessage(raw: string): string {
  const fromDetail = extractJsonString(raw, 'exit_msg');
  return fromDetail;
}

function extractJsonString(raw: string, key: string): string {
  const marker = `"${key}"`;
  const at = raw.indexOf(marker);
  if (at < 0) return '';
  const colon = raw.indexOf(':', at + marker.length);
  if (colon < 0) return '';
  const open = raw.indexOf('"', colon + 1);
  if (open < 0) return '';
  const close = raw.indexOf('"', open + 1);
  if (close < 0) return '';
  return raw.substring(open + 1, close);
}
