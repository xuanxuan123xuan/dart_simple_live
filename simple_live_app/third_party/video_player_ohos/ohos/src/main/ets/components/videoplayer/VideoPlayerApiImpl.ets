// Copyright (c) 2023 Hunan OpenValley Digital Industry Development Co., Ltd.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE_ODID file.

import { FlutterPlugin, FlutterPluginBinding} from '@ohos/flutter_ohos/src/main/ets/embedding/engine/plugins/FlutterPlugin';
import { AbilityPluginBinding, WindowFocusChangedListener } from '@ohos/flutter_ohos/src/main/ets/embedding/engine/plugins/ability/AbilityPluginBinding';
import { BinaryMessenger } from '@ohos/flutter_ohos/src/main/ets/plugin/common/BinaryMessenger';
import BasicMessageChannel, { Reply } from '@ohos/flutter_ohos/src/main/ets/plugin/common/BasicMessageChannel';
import Log from '@ohos/flutter_ohos/src/main/ets/util/Log';
import { FlutterRenderer } from '@ohos/flutter_ohos/src/main/ets/embedding/engine/renderer/FlutterRenderer';
import { SurfaceTextureEntry } from '@ohos/flutter_ohos/src/main/ets/view/TextureRegistry';
import { VideoPlayer } from './VideoPlayer';
import { VideoItem } from './VideoItem';
import { VideoPlayerApi } from './VideoPlayerApi';
import { CommonConstants } from './constants/CommonConstants';
import { CreateMessage, LoopingMessage,
  MixWithOthersMessage,
  PlaybackSpeedMessage,
  PositionMessage,
  TextureMessage, VolumeMessage,
  wrapError } from './Messages';
import { PlayerModel } from './PlayerModel';
import HashMap from '@ohos.util.HashMap';
import { VideoPlayerApiCodec } from './VideoPlayerApiCodec';
import { FlutterState } from './VideoPlayerPlugin';
import resourceManager from '@ohos.resourceManager';
import common from '@ohos.app.ability.common';
import { media } from '@kit.MediaKit';
import { EventChannel, FlutterEngine } from '@ohos/flutter_ohos';
import { GlobalContext } from './util/GlobalContext';
import { window } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { OhosPipManager } from './OhosPipManager';

const TAG: string = "VideoPlayerApiImpl";

/**
 * When the recovery passes run, measured from the foreground signal that started them.
 *
 * The first entry folds the signals of one transition together — returning to the app
 * raises window focus and delivers the Dart-side resume within a few milliseconds. The
 * later passes are cheap insurance against the engine having re-entered aggressive
 * reclaim in the meantime: re-sending the resumed state is a no-op while the engine is
 * already resumed (the lifecycle channel deduplicates on both of its inputs, so nothing
 * even reaches Dart), which makes repeating free.
 *
 * Only the first pass re-binds player output surfaces. That operation is supported and
 * idempotent — the picture-in-picture handover performs the same assignment on every
 * start — but it is not free, so it runs once per transition instead of once per pass.
 */
const RECOVERY_PASS_DELAYS_MS: number[] = [150, 600, 1500, 3000, 6000];

/** The pending recovery pass, -1 when none. */
let recoveryTimer: number = -1;

/** When the recovery chain for the current foreground transition started, 0 when idle. */
let recoveryChainStartMs: number = 0;

/** How many passes of the current chain have run. */
let recoveryPass: number = 0;

function resetRecoveryChain(): void {
  recoveryChainStartMs = 0;
  recoveryPass = 0;
}

/**
 * Runs the next recovery pass of the current foreground transition, then the bounded
 * retries that follow it.
 */
function scheduleForegroundRecovery(source: string): void {
  const api = VideoPlayerApiImpl.instance;
  if (api === null || api.playerCount() === 0) {
    resetRecoveryChain();
    return;
  }
  if (recoveryChainStartMs === 0) {
    recoveryChainStartMs = Date.now();
    recoveryPass = 0;
    Log.i(TAG, `foreground recovery started by ${source}`);
  }
  if (recoveryTimer !== -1 || recoveryPass >= RECOVERY_PASS_DELAYS_MS.length) {
    return;
  }
  const delay = Math.max(0, recoveryChainStartMs + RECOVERY_PASS_DELAYS_MS[recoveryPass] - Date.now());
  recoveryTimer = setTimeout(() => {
    recoveryTimer = -1;
    const current = VideoPlayerApiImpl.instance;
    if (current === null || current.playerCount() === 0) {
      resetRecoveryChain();
      return;
    }
    current.recoverPresentation(source, recoveryPass === 0);
    recoveryPass++;
    if (!current.windowHasFocus()) {
      // Went back to the background: the chain is over, and a backgrounded app must not
      // keep asserting a resumed lifecycle state.
      resetRecoveryChain();
      return;
    }
    if (recoveryPass >= RECOVERY_PASS_DELAYS_MS.length) {
      resetRecoveryChain();
      return;
    }
    scheduleForegroundRecovery("retry");
  }, delay);
}

export class VideoPlayerApiImpl implements WindowFocusChangedListener {
  /** The live instance, used by the module-level recovery scheduler above. */
  static instance: VideoPlayerApiImpl | null = null;

  private videoPlayers: HashMap<String, VideoPlayer> = new HashMap<String, VideoPlayer>();
  private flutterState: FlutterState | null = null;
  private binding: AbilityPluginBinding | null = null;
  private flutterEngine: FlutterEngine | null = null;
  private AudioFocus: Boolean = false;
  private pixelMaps: HashMap<string, image.PixelMap> = new HashMap();
  private pipManager: OhosPipManager | null = null;
  private focusListenerRegistered: boolean = false;
  private hasFocus: boolean = true;

  constructor(flutterState: FlutterState | null, binding: AbilityPluginBinding | null,
    flutterEngine: FlutterEngine | null) {
    this.flutterState = flutterState;
    this.binding = binding;
    this.flutterEngine = flutterEngine;
    if (binding != null) {
      this.pipManager = new OhosPipManager(binding.getAbility().context);
      // Window focus is the only foreground hint this binding exposes. It is a trigger,
      // not the fix on its own: re-binding the output surface does nothing when the
      // engine has stopped presenting externally produced textures at all, which is what
      // recoverPresentation addresses.
      binding.addOnWindowFocusChangedListener(this);
      this.focusListenerRegistered = true;
      VideoPlayerApiImpl.instance = this;
    }
  }

  onWindowFocusChanged(hasFocus: boolean): void {
    this.hasFocus = hasFocus;
    if (!hasFocus) {
      return;
    }
    // A newly focused window is a new foreground transition, so it gets the full set of
    // passes even if a previous chain is still running.
    if (recoveryChainStartMs !== 0) {
      resetRecoveryChain();
    }
    scheduleForegroundRecovery("window focus");
  }

  windowHasFocus(): boolean {
    return this.hasFocus;
  }

  /**
   * Restores video presentation after the app comes back to the foreground.
   *
   * Two independent things have to be undone, and doing only the first is what left the
   * picture frozen for a few seconds before settling:
   *
   * 1. The engine's background resource reclaim. On the paused lifecycle message it
   *    enters an aggressive level that both frees the GPU cache, tears down the
   *    on-screen context, and stops scheduling frames for externally produced textures.
   *    Only a restore decision turns that off, and the restore decision is driven purely
   *    by the "flutter/lifecycle" message — which the embedding layer deduplicates
   *    (LifecycleChannel.sendState compares both the platform state and the last
   *    resulting Flutter state). When that dedup swallows the resume, the engine keeps
   *    the aggressive level forever: audio plays, AVPlayer keeps reporting itself as
   *    playing with a running clock, and the picture never advances again. Re-sending
   *    the resume is safe and idempotent here — the same dedup guarantees that if the
   *    engine really was already resumed, this call is a no-op.
   *
   * 2. AVPlayer's output binding. The texture surface id never changes for the life of a
   *    player, but AVPlayer has to resolve it again after the surface behind it was torn
   *    down and rebuilt, which is what re-assigning the same id makes it do.
   *
   * @param rebindPlayers when false only the lifecycle state is re-asserted. Later passes
   *    of one recovery chain pass false: they exist to cover a reclaim re-entry, and the
   *    surface was already re-bound by the first pass.
   */
  recoverPresentation(source: string, rebindPlayers: boolean): void {
    const engine = this.flutterEngine;
    if (engine !== null) {
      try {
        engine.getLifecycleChannel()?.appIsResumed();
      } catch (error) {
        Log.w(TAG, `Failed to re-send the resumed lifecycle state: ${error}`);
      }
    }
    if (!rebindPlayers) {
      return;
    }
    const reattached = this.rebindLivePlayers();
    Log.i(TAG, `foreground recovery from ${source}, re-bound ${reattached} player(s)`);
  }

  /**
   * Re-binds the output surface of every player that is still bound to it.
   * @returns how many players were re-bound
   */
  rebindLivePlayers(): number {
    if (this.pipManager?.isSurfaceOccupied() === true) {
      // PiP owns the output surface right now; leaving it alone is what keeps the
      // floating window playing.
      return 0;
    }
    let reattached = 0;
    this.videoPlayers.forEach(videoPlayer => {
      if (videoPlayer != null && videoPlayer.isBoundToEngineOutput()) {
        if (videoPlayer.reattachOutputSurface()) {
          reattached++;
        }
      }
    });
    return reattached;
  }

  playerCount(): number {
    return this.videoPlayers.length;
  }

  private disposeAllPlayers(): void {
    this.videoPlayers.forEach(videoPlayer => {
      if (videoPlayer != null) {
        this.pipManager?.clearPlayer(videoPlayer);
        videoPlayer.release();
      }
    });
    this.videoPlayers.clear();
    this.releasePixelMaps();
  }

  private releasePixelMaps(): void {
    this.pixelMaps.forEach((pixelMap: image.PixelMap) => {
      try {
        pixelMap.release();
      } catch (error) {
        Log.w(TAG, `Failed to release pixelMap: ${error}`);
      }
    });
    this.pixelMaps.clear();
  }

  initialize(): void {
    Log.i(TAG, "enter initialize")
    this.disposeAllPlayers();
  }

  detach(): void {
    Log.i(TAG, "enter detach")
    if (VideoPlayerApiImpl.instance === this) {
      VideoPlayerApiImpl.instance = null;
    }
    resetRecoveryChain();
    if (recoveryTimer !== -1) {
      clearTimeout(recoveryTimer);
      recoveryTimer = -1;
    }
    if (this.focusListenerRegistered && this.binding != null) {
      this.binding.removeOnWindowFocusChangedListener(this);
      this.focusListenerRegistered = false;
    }
    this.disposeAllPlayers();
    this.pipManager?.detach();
  }

  getContext(): common.UIAbilityContext {
    if (this.binding == null) {
      throw Error("Illegal binding or context state.");
    }
    return this.binding.getAbility().context;
  }

  async create(arg: CreateMessage): Promise<TextureMessage> {
    let windowClass = await window.getLastWindow(this.getContext())
    GlobalContext.getContext().setObject("windowClass", windowClass)
    GlobalContext.getContext().setObject("globalVideoList", new Array<VideoItem>())
    Log.i(TAG, "enter create");
    if (this.flutterState == null) {
      throw new Error("Illegal flutterState null.");
    }
    let playerModel = new PlayerModel();
    let flutterRenderer = this.flutterState.getTextureRegistry();
    let uri: string = arg.getUri();
    let asset: string = arg.getAsset();
    let playbackProfile: string = arg.getPlaybackProfile().toString();
    let appPlayerGeneration: number | null =
      arg.getAppPlayerGeneration()?.valueOf() ?? null;
    let header: Record<string, string> | null = null;
    arg.getHttpHeaders().forEach((value, key) => {
      if (!header) {
        header = {}
      }
      header[key.toString()] = value.toString();
    })
    let textureId: number = flutterRenderer.getTextureId();
    Log.i(TAG, "create textureId=" + textureId +
      " profile=" + playbackProfile +
      " appGeneration=" + (appPlayerGeneration ?? "none"));
    let surfaceTextureEntry: SurfaceTextureEntry = flutterRenderer.registerTexture(textureId);
    if (asset != null) {
      Log.i(TAG, "asset create called");
      let avMetaExtractor = await media.createAVMetadataExtractor();
      try {
        avMetaExtractor.fdSrc = await this.getContext().resourceManager.getRawFd("flutter_assets/" + asset);
        let mateData = await avMetaExtractor.fetchMetadata();
        if (mateData.hasVideo == CommonConstants.YES) {
          let avImageGenerator = await media.createAVImageGenerator();
          try {
             Log.i(TAG, "asset video create");
            avImageGenerator.fdSrc = await this.getContext().resourceManager.getRawFd("flutter_assets/" + asset);
            let pixelMap = await avImageGenerator.fetchFrameByTime(0, media.AVImageQueryOptions.AV_IMAGE_QUERY_NEXT_SYNC, {
              width: -1,
              height: -1
            });
            this.pixelMaps.set(JSON.stringify(arg), pixelMap);
            flutterRenderer.setTextureBackGroundPixelMap(textureId, this.pixelMaps.get(JSON.stringify(arg)));
          } finally {
            avImageGenerator.release();
          }
        }
      } finally {
        avMetaExtractor.release();
      }
    } else if (uri != null && uri.startsWith("fd://")) {
      Log.i(TAG, "local create called");
      let avMetaExtractor = await media.createAVMetadataExtractor();
      try {
        avMetaExtractor.fdSrc = {
          fd: Number.parseInt(uri.replace("fd://", ""))
        };
        let mateData = await avMetaExtractor.fetchMetadata();
        if (mateData.hasVideo == CommonConstants.YES) {
          let avImageGenerator = await media.createAVImageGenerator();
          try {
             Log.i(TAG, "local video create");
            avImageGenerator.fdSrc = {
              fd: Number.parseInt(uri.replace("fd://", ""))
            };
            let pixelMap = await avImageGenerator.fetchFrameByTime(0, media.AVImageQueryOptions.AV_IMAGE_QUERY_NEXT_SYNC, {
              width: -1,
              height: -1
            });
            this.pixelMaps.set(JSON.stringify(arg), pixelMap);
            flutterRenderer.setTextureBackGroundPixelMap(textureId, this.pixelMaps.get(JSON.stringify(arg)));
          } finally {
            avImageGenerator.release();
          }
        }
      } finally {
        avMetaExtractor.release();
      }
    }
    let eventChannel: EventChannel = new EventChannel(this.flutterState.getBinaryMessenger(), "flutter.io/videoPlayer/videoEvents" + textureId.toString());
    if (asset != null) {
      let rawFileDescriptor: resourceManager.RawFileDescriptor = await this.getContext().resourceManager.getRawFd("flutter_assets/" + asset);
      let videoPlayer = new VideoPlayer(playerModel, surfaceTextureEntry, rawFileDescriptor, null, eventChannel, this.AudioFocus, null, playbackProfile, appPlayerGeneration);
      await videoPlayer.createAVPlayer();
      this.videoPlayers.set(textureId.toString(), videoPlayer);
      this.pipManager?.setActivePlayer(videoPlayer);
    } else if (uri != null) {
      let videoPlayer = new VideoPlayer(playerModel, surfaceTextureEntry, null, uri, eventChannel, this.AudioFocus, header, playbackProfile, appPlayerGeneration);
      await videoPlayer.createAVPlayer();
      this.videoPlayers.set(textureId.toString(), videoPlayer);
      this.pipManager?.setActivePlayer(videoPlayer);
    }

    let textureMessage = new TextureMessage();
    textureMessage.setTextureId(textureId);
    return textureMessage;
  }

  dispose(arg: TextureMessage): void {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    if (videoPlayer != null) {
      this.pipManager?.clearPlayer(videoPlayer);
    }
    videoPlayer?.release();
    this.flutterState?.getTextureRegistry().unregisterTexture(arg.getTextureId().valueOf());
    this.videoPlayers.remove(arg.getTextureId().toString());
    this.releasePixelMaps();
  }

  setLooping(arg: LoopingMessage) {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    Log.d(TAG, "setLooping, id=" + arg.getTextureId() + ", videoPlayer=" + videoPlayer);
    videoPlayer?.setLooping(arg.getIsLooping());
  }

  setVolume(arg: VolumeMessage) {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    Log.d(TAG, "setVolume, id=" + arg.getTextureId() + ", videoPlayer=" + videoPlayer);
    videoPlayer?.setVolume(arg.getVolume().valueOf());
  }

  setPlaybackSpeed(arg: PlaybackSpeedMessage) {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    Log.d(TAG, "setPlaybackSpeed, id=" + arg.getTextureId() + ", videoPlayer=" + videoPlayer);
    let speed: media.PlaybackSpeed | null = arg.getSpeed();
    if (speed != null) {
      videoPlayer?.setSpeed(speed);
    } else {
      Log.w(TAG, "unsupported playBackSpeed!");
    }
  }

  play(arg: TextureMessage) {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    Log.d(TAG, "play, id=" + arg.getTextureId() + ", videoPlayer=" + videoPlayer);
    if (videoPlayer != null) {
      videoPlayer.play();
      this.pipManager?.syncPlaybackState(videoPlayer);
    } else {
      Log.e(TAG, "play  videoPlayer is null");
    }
  }

  position(arg: TextureMessage): PositionMessage {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    Log.d(TAG, "position, id=" + arg.getTextureId() + ", videoPlayer=" + videoPlayer);
    let positionMessage = new PositionMessage();
    positionMessage.setTextureId(arg.getTextureId());
    positionMessage.setPosition(videoPlayer?.getPosition() ?? 0);
    return positionMessage;
  }

  seekTo(arg: PositionMessage) {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    Log.d(TAG, "seekTo, id=" + arg.getTextureId() + ", videoPlayer=" + videoPlayer);
    videoPlayer?.seekTo(arg.getPosition().valueOf());
  }

  pause(arg: TextureMessage) {
    let videoPlayer = this.videoPlayers.get(arg.getTextureId().toString());
    Log.d(TAG, "pause, id=" + arg.getTextureId() + ", videoPlayer=" + videoPlayer);
    videoPlayer?.pause();
    if (videoPlayer != null) {
      this.pipManager?.syncPlaybackState(videoPlayer);
    }
  }

  setMixWithOthers(arg: MixWithOthersMessage) {
    Log.d(TAG, "set MixWithOthers:" + arg.getMixWithOthers());
    this.AudioFocus = arg.getMixWithOthers();
  }

  setup(binaryMessenger: BinaryMessenger): void {
    let api = this;
    if (this.flutterState == null) {
      return;
    }
    this.pipManager?.setup(binaryMessenger);
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.initialize", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          try {
            api.initialize();
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.create", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let createMsg = args[0] as CreateMessage;
          try {
            api.create(createMsg).then((textureMessage: TextureMessage) => {
              wrapped.push(textureMessage);
              reply.reply(wrapped);
            }).catch((err: Error) => {
              let wrappedError = wrapError(err);
              reply.reply(wrappedError);
            });
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.dispose", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let textureMsg = args[0] as TextureMessage;
          try {
            api.dispose(textureMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.setLooping", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let loopMsg = args[0] as LoopingMessage;
          try {
            api.setLooping(loopMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.setVolume", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let volumeMsg = args[0] as VolumeMessage;
          try {
            api.setVolume(volumeMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.setPlaybackSpeed", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let playbackSpeedMsg = args[0] as PlaybackSpeedMessage;
          try {
            api.setPlaybackSpeed(playbackSpeedMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.play", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let textureMsg = args[0] as TextureMessage;
          try {
            api.play(textureMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.position", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let textureMsg = args[0] as TextureMessage;
          try {
            let positionMessage: PositionMessage = api.position(textureMsg);
            wrapped.push(positionMessage);
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.seekTo", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let positionMsg = args[0] as PositionMessage;
          try {
            api.seekTo(positionMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.pause", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let textureMsg = args[0] as TextureMessage;
          try {
            api.pause(textureMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
    {
      const channel: BasicMessageChannel<Object> = new BasicMessageChannel<Object>(
        binaryMessenger, "dev.flutter.pigeon.OhosVideoPlayerApi.setMixWithOthers", VideoPlayerApiCodec.INSTANCE);
      channel.setMessageHandler({
        onMessage(msg: Object, reply: Reply<Object>): void {
          let wrapped = new Array<Object>();
          let args = msg as Array<Object>;
          let mixWithOthersMsg = args[0] as MixWithOthersMessage;
          try {
            api.setMixWithOthers(mixWithOthersMsg);
            wrapped.push(new TextureMessage());
            reply.reply(wrapped);
          } catch (err) {
            let wrappedError = wrapError(err);
            reply.reply(wrappedError);
          }
        }
      });
    }
  }

}
