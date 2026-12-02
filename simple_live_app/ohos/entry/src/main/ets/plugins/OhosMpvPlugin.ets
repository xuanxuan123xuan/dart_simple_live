import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  EventChannel,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult
} from '@ohos/flutter_ohos';
import { EventSink, StreamHandler } from '@ohos/flutter_ohos/src/main/ets/plugin/common/EventChannel';
import { TextureRegistry } from '@ohos/flutter_ohos/src/main/ets/view/TextureRegistry';
import common from '@ohos.app.ability.common';
import { PipPlaybackTarget } from '../pip/PipSurfaceRegistry';
import { OhosPipManager } from '../pip/OhosPipManager';
import mpvNapi from 'libmpv_napi.so';

const TAG = 'OhosMpvPlugin';
const METHOD_CHANNEL = 'simple_live/ohos_mpv';
const EVENT_CHANNEL = 'simple_live/ohos_mpv_events';
interface MpvEvent {
  kind: string;
  name: string;
  value: string;
  text: string;
  level: string;
  category: string;
  code: number;
  gen: number;
}

class MpvStreamHandler implements StreamHandler {
  private sink: EventSink | null = null;
  private onEvent: (event: MpvEvent) => void;

  constructor(onEvent: (event: MpvEvent) => void) {
    this.onEvent = onEvent;
  }

  onListen(args: Object, events: EventSink): void {
    this.sink = events;
    const forward = (event: MpvEvent) => {
      this.onEvent(event);
      if (this.sink !== null) {
        this.sink.success({
          'kind': event.kind,
          'name': event.name,
          'value': event.value,
          'text': event.text,
          'level': event.level,
          'category': event.category,
          'code': event.code,
          'gen': event.gen
        });
      }
    };
    mpvNapi.setEventCallback(forward);
  }

  onCancel(args: Object): void {
    this.sink = null;
  }
}

export default class OhosMpvPlugin implements FlutterPlugin, MethodCallHandler, PipPlaybackTarget {
  private context: common.UIAbilityContext;
  private pipManager?: OhosPipManager;
  private channel?: MethodChannel;
  private eventChannel?: EventChannel;
  private textureRegistry?: TextureRegistry;
  private textureId: number = -1;
  private cachedSurfaceId: string = '';
  // Keep Flutter geometry separate from the PiP XComponent's buffer size.
  // The native g_geoW/g_geoH describe whichever output is currently active.
  private flutterSurfaceWidth: number = 1920;
  private flutterSurfaceHeight: number = 1080;
  private pipOutputActive: boolean = false;
  // Surface hand-offs are asynchronous. Only the newest hand-off may change
  // the output-state flag when its Promise settles.
  private surfaceSwitchSeq: number = 0;
  // Monotonic token handed to each Dart controller on create(); used by
  // dispose() to ignore stale controllers whose room has already switched.
  private createSeq: number = 0;
  private playbackOwner: string = '';
  private recordingChanging: boolean = false;
  private recordingActive: boolean = false;
  private recordingGeneration: number = 0;
  private recordingPath: string = '';

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'OhosMpvPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.textureRegistry = binding.getTextureRegistry();
    this.channel = new MethodChannel(binding.getBinaryMessenger(), METHOD_CHANNEL);
    this.channel.setMethodCallHandler(this);
    this.eventChannel = new EventChannel(binding.getBinaryMessenger(), EVENT_CHANNEL);
    this.eventChannel.setStreamHandler(new MpvStreamHandler((event: MpvEvent) => {
      if (event.gen === this.createSeq && event.kind === 'property' && event.name === 'pause') {
        this.pipManager?.syncPlaybackState(this);
      }
    }));
    // Picture-in-picture manager now lives here (mpv is the only playback
    // backend) instead of inside the removed video_player_ohos plugin. It
    // registers the 'simple_live/ohos_pip' channel that OhosPipService talks
    // to from Dart.
    this.pipManager = new OhosPipManager(this.context);
    this.pipManager.setup(binding.getBinaryMessenger());
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.pipManager?.clearPlayer(this);
    this.pipManager?.detach();
    this.pipManager = undefined;
    try {
      mpvNapi.destroy();
    } catch (error) {
      hilog.warn(0x3200, TAG, 'mpv destroy during engine detach failed: ' + `${error}`);
    }
    this.channel?.setMethodCallHandler(null);
    this.channel = undefined;
    this.eventChannel?.setStreamHandler(null);
    this.eventChannel = undefined;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'create' &&
      (call.argument('generation') as number) !== this.createSeq) {
      result.error('stale_player', 'Playback session has been replaced.', null);
      return;
    }
    switch (call.method) {
      case 'create':
        this.create(call.argument('localPlayback') === true, result);
        break;
      case 'loadFile':
        if (!this.playbackOwner) {
          result.error('stale_player', 'Playback session is closed.', null);
        } else if (this.recordingActive || this.recordingChanging) {
          result.error('recording_busy', 'Stop recording before changing streams.', null);
        } else {
          this.loadFile(call, result);
        }
        break;
      case 'setProperty':
        mpvNapi.setPropertyString(
          call.argument('name') as string,
          call.argument('value') as string,
          call.argument('generation') as number
        ).then(() => result.success(null)).catch((error: Error) => {
          result.error('mpv_property_failed', `${error}`, null);
        });
        break;
      case 'recordingInit':
        if (this.recordingActive || this.recordingChanging) {
          result.error('recording_busy', 'Stop recording before reinitializing.', null);
          break;
        }
        this.recordingGeneration = this.createSeq;
        result.success(this.recordingCapabilities());
        break;
      case 'recordingStartJob':
        this.startRecording(call.argument('path') as string, result);
        break;
      case 'recordingCancelJob':
        this.stopRecording(result);
        break;
      case 'recordingReleaseJob':
        if (this.recordingActive || this.recordingChanging) {
          result.error('recording_busy', 'Stop recording before release.', null);
        } else {
          mpvNapi.releaseStreamRecord(this.createSeq);
          this.recordingGeneration = 0;
          result.success(null);
        }
        break;
      case 'recordingPollJob':
        result.success({
          'initialized': this.recordingGeneration === this.createSeq,
          'active': this.recordingActive || this.recordingChanging,
          'generation': this.recordingGeneration,
          'nativeError': mpvNapi.getStreamRecordError(this.createSeq),
          'path': this.recordingPath
        });
        break;
      case 'getRecordingCapabilities':
        result.success(this.recordingCapabilities());
        break;
      case 'verifyRecordingTimeline':
        result.success({'supported': false, 'confirmed': false,
          'code': 'recording_unavailable',
          'reason': '鸿蒙录制暂未提供媒体时间轴'});
        break;
      case 'getProperty':
        result.success(mpvNapi.getPropertyString(call.argument('name') as string));
        break;
      case 'setGeometry':
      case 'reconfigureSurface':
        this.reconfigureFlutterSurface(call, result);
        break;
      case 'getSurfaceSize':
        result.success(this.pipOutputActive
          ? { 'width': this.flutterSurfaceWidth, 'height': this.flutterSurfaceHeight }
          : mpvNapi.getSurfaceSize());
        break;
      case 'command':
        mpvNapi.commandString(call.argument('cmd') as string);
        result.success(null);
        break;
      case 'dispose':
        this.disposePlayback(result);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private probeStreamRecord(): boolean {
    try {
      return mpvNapi.probeStreamRecord();
    } catch (error) {
      hilog.warn(0x3200, TAG, 'stream-record probe failed: ' + `${error}`);
      return false;
    }
  }

  private recordingCapabilities(): Record<string, boolean | string | number> {
    const available = this.playbackOwner === 'live' && this.probeStreamRecord();
    return {
      'generation': this.createSeq,
      'streamRecord': available,
      'nativeRecording': available,
      'recordingTimeline': false,
      'danmakuBurn': false,
      'code': available ? 'mpv_stream_record' : 'recording_unavailable',
      'reason': available ? '' : '当前播放器未提供 stream-record'
    };
  }

  private startRecording(path: string, result: MethodResult): void {
    if (this.playbackOwner !== 'live' || this.recordingGeneration !== this.createSeq ||
      !this.probeStreamRecord()) {
      result.error('recording_unavailable', '当前直播播放器未提供 MKV 录制入口', null);
      return;
    }
    if (this.recordingActive || this.recordingChanging) {
      result.error('recording_busy', 'Recording is already active.', null);
      return;
    }
    const generation = this.createSeq;
    // A timed-out native reply can leave the property set. Keep ownership
    // until Dart explicitly clears it, even when the start call fails.
    this.recordingActive = true;
    this.recordingPath = path;
    this.recordingChanging = true;
    mpvNapi.setStreamRecord(path, generation).then(() => {
      this.recordingChanging = false;
      result.success({'path': path, 'generation': generation});
    }).catch((error: Error) => {
      this.recordingChanging = false;
      result.error('mpv_recording_failed', String(error), null);
    });
  }

  private stopRecording(result: MethodResult): void {
    if (this.recordingChanging) {
      result.error('recording_busy', 'Recording is changing state.', null);
      return;
    }
    if (!this.recordingActive) {
      result.success(null);
      return;
    }
    this.recordingChanging = true;
    mpvNapi.setStreamRecord('', this.createSeq).then(() => {
      this.recordingChanging = false;
      this.recordingActive = false;
      this.recordingPath = '';
      result.success(null);
    }).catch((error: Error) => {
      this.recordingChanging = false;
      result.error('mpv_recording_failed', String(error), null);
    });
  }

  private disposePlayback(result: MethodResult): void {
    if (!this.playbackOwner) {
      result.success(null);
      return;
    }
    if (this.recordingChanging || this.recordingActive) {
      result.error('recording_busy', 'Stop recording before releasing playback.', null);
      return;
    }
    const generation = this.createSeq;
    if (this.playbackOwner === 'live') this.pipManager?.clearPlayer(this);
    // Keep the singleton leased until native stop has completed. An old
    // live controller can still be replaced by a newer live generation.
    mpvNapi.commandStringAsync('stop', generation).then(() => {
      if (generation === this.createSeq) this.playbackOwner = '';
      result.success(null);
    }).catch((error: Error) => {
      if (generation !== this.createSeq) {
        result.success(null);
      } else {
        result.error('mpv_stop_failed', String(error), null);
      }
    });
  }

  private create(localPlayback: boolean, result: MethodResult): void {
    if (this.playbackOwner === 'local' || (localPlayback && this.playbackOwner !== '')) {
      result.error('playback_busy', '请先退出直播间或关闭当前回放', null);
      return;
    }
    if (this.recordingActive || this.recordingChanging) {
      result.error('recording_busy', 'Stop recording before replacing playback.', null);
      return;
    }
    const registry = this.textureRegistry;
    if (registry === undefined) {
      result.error('no_registry', 'TextureRegistry unavailable', null);
      return;
    }
    if (this.textureId >= 0) {
      this.createSeq++;
      if (mpvNapi.activateGeneration !== undefined) {
        mpvNapi.activateGeneration(this.createSeq);
      }
      this.playbackOwner = localPlayback ? 'local' : 'live';
      if (!localPlayback) this.pipManager?.setActivePlayer(this);
      result.success({
        'textureId': this.textureId,
        'surfaceId': this.cachedSurfaceId,
        'generation': this.createSeq
      });
      return;
    }
    const textureId: number = registry.getTextureId();
    const entry = registry.registerTexture(textureId);
    this.textureId = textureId;
    this.cachedSurfaceId = entry.getSurfaceId().toString();
    hilog.info(0x3200, TAG, 'create: before napi init');
    const initialized = mpvNapi.init(this.cachedSurfaceId, 1920, 1080);
    if (initialized === false) {
      this.textureId = -1;
      this.cachedSurfaceId = '';
      result.error('mpv_init_failed', 'libmpv 初始化失败。', null);
      return;
    }
    hilog.info(0x3200, TAG, 'create: after napi init');
    this.createSeq++;
    if (mpvNapi.activateGeneration !== undefined) {
      mpvNapi.activateGeneration(this.createSeq);
    }
    this.playbackOwner = localPlayback ? 'local' : 'live';
    if (!localPlayback) this.pipManager?.setActivePlayer(this);
    result.success({
      'textureId': this.textureId,
      'surfaceId': this.cachedSurfaceId,
      'generation': this.createSeq
    });
  }

  private loadFile(call: MethodCall, result: MethodResult): void {
    const url = call.argument('url') as string;
    const headers = call.argument('headers') as Record<string, string> | null;
    let joined = '';
    if (headers !== null && headers !== undefined) {
      const parts: string[] = [];
      for (const key of Object.keys(headers)) {
        if (/[\r\n:]/.test(key) || /[\r\n]/.test(headers[key])) {
          result.error('invalid_header', 'Playback headers contain invalid characters.', null);
          return;
        }
        // mpv parses http-header-fields as a comma-separated list. Cookies
        // and User-Agent values can contain commas and backslashes.
        parts.push(`${key}: ${headers[key]}`.replace(/\\/g, '\\\\').replace(/,/g, '\\,'));
      }
      joined = parts.join(',');
    }
    if (this.playbackOwner === 'local') {
      if (!url.startsWith('file:///')) {
        result.error('invalid_local_file', 'Recording playback requires a local file.', null);
        return;
      }
      mpvNapi.loadFile(url, '', this.createSeq, true).then(() => result.success(null))
        .catch((error: Error) => result.error('mpv_load_failed', String(error), null));
    } else {
      mpvNapi.loadFile(url, joined, this.createSeq);
      result.success(null);
    }
  }

  private reconfigureFlutterSurface(call: MethodCall, result: MethodResult): void {
    const width = call.argument('width') as number;
    const height = call.argument('height') as number;
    if (!Number.isInteger(width) || !Number.isInteger(height) ||
      width < 16 || height < 16 || width > 32768 || height > 32768) {
      result.error('mpv_geometry_failed', 'Invalid Flutter surface dimensions.', null);
      return;
    }
    this.flutterSurfaceWidth = width;
    this.flutterSurfaceHeight = height;
    if (this.pipOutputActive) {
      // Remember new stream geometry for restore without resizing the PiP
      // output behind its XComponent. PiP owns its own surface dimensions.
      result.success(null);
      return;
    }
    mpvNapi.reconfigureSurface(width, height, this.createSeq)
      .then(() => result.success(null)).catch((error: Error) => {
        result.error('mpv_reconfigure_failed', `${error}`, null);
      });
  }

  play(): void {
    mpvNapi.setPropertyString('pause', 'no', this.createSeq).catch(() => {});
  }

  pause(): void {
    mpvNapi.setPropertyString('pause', 'yes', this.createSeq).catch(() => {});
  }

  isPlaying(): boolean {
    return mpvNapi.getPropertyString('pause') !== 'yes';
  }

  useOutputSurface(surfaceId: string, width?: number, height?: number): void {
    this.queueSurfaceSwitch(surfaceId, width, height, true, 'useOutputSurface');
  }

  restoreOutputSurface(): void {
    if (this.cachedSurfaceId.length === 0) {
      return;
    }
    this.queueSurfaceSwitch(
      this.cachedSurfaceId,
      this.flutterSurfaceWidth,
      this.flutterSurfaceHeight,
      false,
      'restoreOutputSurface'
    );
  }

  private queueSurfaceSwitch(
    surfaceId: string,
    width: number | undefined,
    height: number | undefined,
    pipStateOnStart: boolean,
    operationName: string
  ): void {
    const normalizedSurfaceId = surfaceId.trim();
    if (normalizedSurfaceId.length === 0) {
      throw new Error('Picture-in-picture output surface is unavailable.');
    }
    if ((width === undefined) !== (height === undefined)) {
      throw new Error('Surface dimensions must be provided together.');
    }

    let normalizedWidth: number | undefined;
    let normalizedHeight: number | undefined;
    if (width !== undefined && height !== undefined) {
      if (!Number.isFinite(width) || !Number.isFinite(height) ||
        width < 16 || height < 16 || width > 32768 || height > 32768) {
        throw new Error('Invalid output surface dimensions.');
      }
      normalizedWidth = Math.round(width);
      normalizedHeight = Math.round(height);
    }

    const switchSeq = ++this.surfaceSwitchSeq;
    const pipStateOnFailure = this.pipOutputActive;
    this.pipOutputActive = pipStateOnStart;
    try {
      const operation: Promise<void> = normalizedWidth !== undefined && normalizedHeight !== undefined
        ? mpvNapi.switchSurface(
          normalizedSurfaceId,
          this.createSeq,
          normalizedWidth,
          normalizedHeight
        )
        : mpvNapi.switchSurface(normalizedSurfaceId, this.createSeq);
      operation.catch((error: Error) => {
        if (switchSeq === this.surfaceSwitchSeq) {
          this.pipOutputActive = pipStateOnFailure;
        }
        hilog.error(0x3200, TAG,
          operationName + ' failed surfaceId=' + normalizedSurfaceId +
          ' error=' + error.message);
      });
    } catch (error) {
      if (switchSeq === this.surfaceSwitchSeq) {
        this.pipOutputActive = pipStateOnFailure;
      }
      hilog.error(0x3200, TAG,
        operationName + ' threw surfaceId=' + normalizedSurfaceId +
        ' error=' + `${error}`);
    }
  }
}
