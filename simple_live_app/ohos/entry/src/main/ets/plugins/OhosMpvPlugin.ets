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
  playerId: number;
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
          'playerId': event.playerId,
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

export default class OhosMpvPlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private pipManager?: OhosPipManager;
  private channel?: MethodChannel;
  private eventChannel?: EventChannel;
  private textureRegistry?: TextureRegistry;
  private static nextId: number = 0;
  private players: Map<number, MpvSession> = new Map();
  private mainPlayer?: MpvSession;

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
      const main = this.mainPlayer;
      if (main && event.playerId === main.playerId && event.gen === main.generation &&
        event.kind === 'property' && event.name === 'pause') {
        this.pipManager?.syncPlaybackState(main);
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
    this.players.forEach((player: MpvSession) => {
      this.release(player).catch((error: Error) => hilog.warn(0x3200, TAG, error.message));
    });
    this.pipManager?.detach();
    this.pipManager = undefined;
    this.channel?.setMethodCallHandler(null);
    this.channel = undefined;
    this.eventChannel?.setStreamHandler(null);
    this.eventChannel = undefined;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'create') {
      this.create(call, result);
      return;
    }
    const recording = call.method.startsWith('recording') ||
      call.method === 'getRecordingCapabilities' || call.method === 'verifyRecordingTimeline';
    // Existing recording clients identify the main player by its unique generation.
    const id = call.argument('playerId') as number;
    const player = recording && !id ? this.mainPlayer : this.players.get(id);
    if (!player || (call.argument('generation') as number) !== player.generation) {
      result.error('stale_player', 'Playback session has been replaced.', null);
      return;
    }
    if (recording && player !== this.mainPlayer) {
      result.error('not_main_player', 'Recording requires the main player.', null);
      return;
    }
    if (call.method === 'dispose') {
      this.release(player).then(() => result.success(null))
        .catch((error: Error) => result.error('mpv_release_failed', error.message, null));
      return;
    }
    player.handle(call, result);
  }

  private async release(player: MpvSession): Promise<void> {
    this.players.delete(player.playerId);
    if (player === this.mainPlayer) {
      this.pipManager?.clearPlayer(player);
      this.mainPlayer = undefined;
    }
    try {
      await mpvNapi.destroy(player.playerId);
    } finally {
      this.textureRegistry?.unregisterTexture(player.textureId);
    }
  }

  private create(call: MethodCall, result: MethodResult): void {
    const registry = this.textureRegistry;
    if (!registry) {
      result.error('no_registry', 'TextureRegistry unavailable', null);
      return;
    }
    const role = call.argument('role') as string;
    const main = role !== 'tile' && role !== 'preview';
    const generation = ++OhosMpvPlugin.nextId;
    // Keep the main Vulkan device during direct room replacements. Secondary
    // surfaces must never inherit it or participate in system PiP.
    let player = main ? this.mainPlayer : undefined;
    if (!player) {
      const textureId = registry.getTextureId();
      const entry = registry.registerTexture(textureId);
      const surfaceId = entry.getSurfaceId().toString();
      const width = main ? 1920 : role === 'preview' ? 854 : 1280;
      const height = main ? 1080 : role === 'preview' ? 480 : 720;
      try {
        if (!mpvNapi.init(generation, surfaceId, width, height)) {
          throw new Error('libmpv 初始化失败。');
        }
      } catch (error) {
        registry.unregisterTexture(textureId);
        result.error('mpv_init_failed', String(error), null);
        return;
      }
      player = new MpvSession(generation, textureId, surfaceId, width, height);
      this.players.set(player.playerId, player);
    }
    player.generation = generation;
    mpvNapi.activateGeneration(player.playerId, generation);
    if (main) {
      this.mainPlayer = player;
      this.pipManager?.setActivePlayer(player);
    }
    result.success({
      'playerId': player.playerId,
      'textureId': player.textureId,
      'surfaceId': player.cachedSurfaceId,
      'generation': generation
    });
  }
}

class MpvSession implements PipPlaybackTarget {
  readonly playerId: number;
  generation: number = 0;
  readonly textureId: number;
  readonly cachedSurfaceId: string;
  // Keep Flutter geometry separate from the PiP XComponent's buffer size.
  // The native g_geoW/g_geoH describe whichever output is currently active.
  private flutterSurfaceWidth: number = 1920;
  private flutterSurfaceHeight: number = 1080;
  private pipOutputActive: boolean = false;
  // Surface hand-offs are asynchronous. Only the newest hand-off may change
  // the output-state flag when its Promise settles.
  private surfaceSwitchSeq: number = 0;
  private recordingActive: boolean = false;
  private recordingGeneration: number = 0;
  private recordingPath: string = '';


  constructor(playerId: number, textureId: number, surfaceId: string, width: number, height: number) {
    this.playerId = playerId;
    this.textureId = textureId;
    this.cachedSurfaceId = surfaceId;
    this.flutterSurfaceWidth = width;
    this.flutterSurfaceHeight = height;
  }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'loadFile':
        this.loadFile(call, result);
        break;
      case 'setProperty':
        mpvNapi.setPropertyString(this.playerId,
          call.argument('name') as string,
          call.argument('value') as string,
          call.argument('generation') as number
        ).then(() => result.success(null)).catch((error: Error) => {
          result.error('mpv_property_failed', `${error}`, null);
        });
        break;
      case 'recordingInit':
        if (this.recordingActive) {
          result.error('recording_busy', 'Stop recording before reinitializing.', null);
          break;
        }
        const nativeRecording = this.probeStreamRecord();
        this.recordingGeneration = call.argument('generation') as number;
        this.recordingActive = false;
        this.recordingPath = '';
        result.success({'generation': this.recordingGeneration,
          'streamRecord': nativeRecording,
          'nativeRecording': nativeRecording,
          'recordingTimeline': false,
          'danmakuBurn': false,
          'code': nativeRecording
            ? 'mpv_stream_record' : 'recording_unavailable',
          'reason': nativeRecording
            ? '' : '当前设备不支持录制：当前 libmpv 未提供 stream-record'});
        break;
      case 'recordingStartJob':
        if (!this.probeStreamRecord()) {
          result.error('recording_unavailable',
            '当前设备不支持录制：当前 libmpv 未提供 stream-record', null);
          break;
        }
        if (this.recordingActive) {
          result.error('recording_busy', 'Recording is already active.', null);
          break;
        }
        const recordingPath = call.argument('path') as string;
        const recordingGeneration = call.argument('generation') as number;
        mpvNapi.setStreamRecord(this.playerId, recordingPath, recordingGeneration)
          .then(() => {
            this.recordingActive = true;
            this.recordingGeneration = recordingGeneration;
            this.recordingPath = recordingPath;
            result.success({'path': recordingPath, 'generation': recordingGeneration});
          })
          .catch((error: Error) => result.error('mpv_recording_failed', String(error), null));
        break;
      case 'recordingCancelJob':
        if (!this.recordingActive) {
          result.success(null);
          break;
        }
        mpvNapi.setStreamRecord(this.playerId, '', call.argument('generation') as number)
          .then(() => {
            this.recordingActive = false;
            this.recordingPath = '';
            result.success(null);
          })
          .catch((error: Error) => result.error('mpv_recording_failed', String(error), null));
        break;
      case 'recordingReleaseJob':
        if (this.recordingActive) {
          result.error('recording_busy', 'Stop recording before release.', null);
        } else {
          this.recordingGeneration = 0;
          this.recordingPath = '';
          result.success(null);
        }
        break;
      case 'recordingPollJob':
        result.success({
          'initialized': this.recordingGeneration === (call.argument('generation') as number),
          'active': this.recordingActive,
          'generation': this.recordingGeneration,
          'path': this.recordingPath
        });
        break;
      case 'getRecordingCapabilities':
        const capabilitiesAvailable = this.probeStreamRecord();
        result.success({'streamRecord': capabilitiesAvailable,
          'nativeRecording': capabilitiesAvailable,
          'mkvMuxer': capabilitiesAvailable, 'recordingTimeline': false,
          'recordingArguments': false, 'danmakuBurn': false,
          'code': capabilitiesAvailable
            ? 'mpv_stream_record' : 'recording_unavailable',
          'reason': capabilitiesAvailable
            ? '' : '当前设备不支持录制：当前 libmpv 未提供 stream-record'});
        break;
      case 'verifyRecordingTimeline':
        result.success({'supported': false, 'confirmed': false,
          'code': 'recording_unavailable',
          'reason': '当前设备不支持录制：鸿蒙 Native 录制组件未提供'});
        break;
      case 'getProperty':
        result.success(mpvNapi.getPropertyString(this.playerId, call.argument('name') as string));
        break;
      case 'setGeometry':
      case 'reconfigureSurface':
        this.reconfigureFlutterSurface(call, result);
        break;
      case 'getSurfaceSize':
        result.success(this.pipOutputActive
          ? { 'width': this.flutterSurfaceWidth, 'height': this.flutterSurfaceHeight }
          : mpvNapi.getSurfaceSize(this.playerId));
        break;
      case 'command':
        mpvNapi.commandString(this.playerId, call.argument('cmd') as string);
        result.success(null);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private probeStreamRecord(): boolean {
    try {
      return mpvNapi.probeStreamRecord(this.playerId);
    } catch (error) {
      hilog.warn(0x3200, TAG, 'stream-record probe failed: ' + `${error}`);
      return false;
    }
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
    mpvNapi.loadFile(this.playerId, url, joined, call.argument('generation') as number);
    result.success(null);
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
    mpvNapi.reconfigureSurface(this.playerId, width, height, this.generation)
      .then(() => result.success(null)).catch((error: Error) => {
        result.error('mpv_reconfigure_failed', `${error}`, null);
      });
  }

  play(): void {
    mpvNapi.setPropertyString(this.playerId, 'pause', 'no', this.generation).catch(() => {});
  }

  pause(): void {
    mpvNapi.setPropertyString(this.playerId, 'pause', 'yes', this.generation).catch(() => {});
  }

  isPlaying(): boolean {
    return mpvNapi.getPropertyString(this.playerId, 'pause') !== 'yes';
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
        ? mpvNapi.switchSurface(this.playerId,
          normalizedSurfaceId,
          this.generation,
          normalizedWidth,
          normalizedHeight
        )
        : mpvNapi.switchSurface(this.playerId, normalizedSurfaceId, this.generation);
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
