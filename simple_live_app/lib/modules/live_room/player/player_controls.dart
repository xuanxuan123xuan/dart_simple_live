import 'dart:async';
import 'dart:io';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/live_listening_panel.dart';
import 'package:simple_live_app/modules/live_room/player/live_player_layout.dart';
import 'package:simple_live_app/modules/live_room/player/native_danmaku_panel.dart';
import 'package:simple_live_app/modules/live_room/player/player_control_interaction.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_quick_access_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_live_room_panel.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/modules/recordings/recording_menu_tile.dart';
import 'package:simple_live_app/services/recording/recording_viewport.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';
import 'package:simple_live_app/widgets/superchat_card.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:window_manager/window_manager.dart';

Widget playerControls(
  VideoState videoState,
  LiveRoomController controller,
) {
  return Obx(() {
    if (!controller.videoPresentationEnabled) {
      return _buildLiveListeningControls(controller);
    }
    if (controller.fullScreenState.value) {
      return buildFullControls(
        videoState,
        controller,
      );
    }
    return buildControls(
      videoState.context.orientation == Orientation.portrait,
      videoState,
      controller,
    );
  });
}

Widget _buildLiveListeningControls(LiveRoomController controller) {
  return StreamBuilder<bool>(
    stream: controller.player.stream.playing,
    initialData: controller.player.state.playing,
    builder: (context, playingSnapshot) => StreamBuilder<bool>(
      stream: controller.player.stream.buffering,
      initialData: controller.player.state.buffering,
      builder: (context, bufferingSnapshot) => StreamBuilder<double>(
        stream: controller.player.stream.volume,
        initialData: controller.player.state.volume,
        builder: (context, volumeSnapshot) => Obx(
          () => LiveListeningPanel(
            avatarUrl: controller.detail.value?.userAvatar ?? '',
            userName: controller.detail.value?.userName ?? '',
            title: controller.detail.value?.title ?? '',
            isListening: controller.listeningMode.value,
            isChanging: controller.listeningModeChanging.value,
            canToggleMode: controller.canToggleListeningMode &&
                (controller.liveStatus.value ||
                    (playingSnapshot.data ?? false) ||
                    (bufferingSnapshot.data ?? false)),
            isPlaying: playingSnapshot.data ?? false,
            isBuffering: bufferingSnapshot.data ?? false,
            isFetching: controller.waitingForPlaybackUrl.value,
            isOffline:
                controller.roomLiveState.value == LiveStatusState.offline,
            errorMessage: controller.errorMsg.value,
            volume:
                ((volumeSnapshot.data ?? 0) / 100).clamp(0.0, 1.0).toDouble(),
            onTogglePlayback: () =>
                unawaited(_toggleListeningPlayback(controller)),
            onVolumeChanged: (volume) => unawaited(
              controller.setSessionPlayerVolume(volume * 100, persist: true),
            ),
            onReturnToVideo: () => unawaited(controller.toggleListeningMode()),
            showFullscreenExit: controller.fullScreenState.value,
            onExitFullscreen: () {
              if (controller.smallWindowState.value) {
                controller.exitSmallWindow();
              } else {
                controller.exitFull();
              }
            },
          ),
        ),
      ),
    ),
  );
}

Future<void> _toggleListeningPlayback(LiveRoomController controller) async {
  if (controller.player.state.playing) {
    await controller.player.pause();
    return;
  }
  await controller.player.play();
}

EdgeInsets _fullScreenControlPadding(BuildContext context) {
  final mediaQuery = MediaQuery.of(context);
  if (Platform.isIOS && mediaQuery.orientation == Orientation.landscape) {
    final padding = mediaQuery.viewPadding;
    // iOS 横屏时 viewPadding.top 通常为 0（状态栏在侧边），
    // 但底部需要保留 home indicator 安全区，顶部至少 8pt 呼吸感。
    return EdgeInsets.only(
      left: padding.left,
      right: padding.right,
      top: padding.top > 0 ? padding.top : 8,
      bottom: padding.bottom > 0 ? padding.bottom : 8,
    );
  }
  return mediaQuery.padding;
}

Widget buildFullControls(
  VideoState videoState,
  LiveRoomController controller,
) {
  final padding = _fullScreenControlPadding(videoState.context);
  final volumeButtonKey = GlobalKey();
  final controls = _buildPlayerMouseRegion(
    videoState: videoState,
    controller: controller,
    child: Stack(
      children: [
        const SizedBox.expand(),
        buildDanmuView(videoState.context, controller, videoState: videoState),
        buildPlayerSuperChatOverlay(controller),
        _buildBufferingIndicator(videoState),
        buildPlayerGestureLayer(
          controller,
          enableQuickAccessLongPress: true,
        ),
        buildFullTopBar(
          controller,
          padding: padding,
        ),
        buildFullBottomBar(
          controller,
          padding: padding,
          volumeButtonKey: volumeButtonKey,
        ),
        _buildSideLockButton(
          controller,
          padding: padding,
          alignLeft: false,
        ),
        _buildSideLockButton(
          controller,
          padding: padding,
          alignLeft: true,
        ),
        buildGestureTip(controller),
        _buildRecordingIndicator(controller),
      ],
    ),
  );

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return buildDesktopPlayerWindow(
      smallWindow: controller.smallWindowState.value,
      child: controls,
    );
  }
  return controls;
}

Widget buildDesktopPlayerWindow({
  required bool smallWindow,
  required Widget child,
}) {
  if (!smallWindow) return child;

  // DragToMoveArea 会抢走播放器的双击并切换窗口最大化，小窗只需要拖动。
  return GestureDetector(
    behavior: HitTestBehavior.translucent,
    onPanStart: (_) => windowManager.startDragging(),
    child: child,
  );
}

bool _lockButtonVisible(LiveRoomController controller) =>
    controller.lockControlsState.value
        ? controller.showLockEdgeState.value
        : controller.showControlsState.value;

Widget buildLockButton(LiveRoomController controller) {
  return Obx(() {
    final locked = controller.lockControlsState.value;
    return Center(
      child: IosActionBar(
        playerOverlay: true,
        width: 44,
        height: 44,
        floating: true,
        dark: true,
        eager: true,
        visible: _lockButtonVisible(controller),
        canInteract: () =>
            controller.fullScreenState.value &&
            controller.lockControlsState.value == locked &&
            _lockButtonVisible(controller),
        actions: [
          IosAction(
            locked ? '解锁控件' : '锁定控件',
            locked ? 'lock.fill' : 'lock.open',
            controller.setLockState,
          ),
        ],
        fallback: GlassSurface(
          role: GlassSurfaceRole.platformViewControl,
          radius: 18,
          disablePlatformViewBackdrop: true,
          onTap: controller.setLockState,
          child: SizedBox.square(
            dimension: 40,
            child: Icon(
              locked ? Icons.lock_outline_rounded : Icons.lock_open_outlined,
              color: Colors.white,
              size: 20,
            ),
          ),
        ),
      ),
    );
  });
}

Widget buildControls(
  bool isPortrait,
  VideoState videoState,
  LiveRoomController controller,
) {
  final volumeButtonKey = GlobalKey();
  return _buildPlayerMouseRegion(
    videoState: videoState,
    controller: controller,
    child: Stack(
      children: [
        const SizedBox.expand(),
        buildDanmuView(videoState.context, controller, videoState: videoState),
        buildPlayerSuperChatOverlay(controller),
        _buildBufferingIndicator(videoState),
        buildPlayerGestureLayer(controller),
        buildNormalBottomBar(
          controller,
          isPortrait: isPortrait,
          volumeButtonKey: volumeButtonKey,
        ),
        buildGestureTip(controller),
        _buildRecordingIndicator(controller),
      ],
    ),
  );
}

Widget _buildPlayerMouseRegion({
  required VideoState videoState,
  required LiveRoomController controller,
  required Widget child,
}) {
  return Obx(
    () => MouseRegion(
      cursor: controller.hideMouseCursorState.value
          ? SystemMouseCursors.none
          : SystemMouseCursors.basic,
      onEnter: controller.onEnter,
      onExit: controller.onExit,
      onHover: (event) {
        controller.resetHideMouseCursorTimer();
        controller.showMouseCursor();
        controller.onHover(event, videoState.context);
      },
      child: child,
    ),
  );
}

Widget buildPlayerSuperChatOverlay(LiveRoomController controller) {
  return Obx(() {
    if (!controller.videoPresentationEnabled ||
        !AppSettingsController.instance.playershowSuperChat.value) {
      return const SizedBox.shrink();
    }
    return Positioned(
      left: 24,
      bottom: 24,
      child: PlayerSuperChatOverlay(controller: controller),
    );
  });
}

Widget _buildRecordingIndicator(LiveRoomController controller) {
  final recording = controller.recording;
  return Positioned(
    top: 52,
    left: 12,
    child: AnimatedBuilder(
      animation: recording,
      builder: (context, _) {
        if (!recording.active) return const SizedBox.shrink();
        final seconds = recording.elapsed.inSeconds;
        final hours = (seconds ~/ 3600).toString().padLeft(2, '0');
        final minutes = (seconds ~/ 60 % 60).toString().padLeft(2, '0');
        final remainder = (seconds % 60).toString().padLeft(2, '0');
        return IgnorePointer(
          child: SafeArea(
            bottom: false,
            child: GlassSurface(
              role: GlassSurfaceRole.platformViewControl,
              radius: 20,
              disablePlatformViewBackdrop: true,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('live-room-recording-indicator'),
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.fiber_manual_record,
                          color: Colors.redAccent, size: 14),
                      const SizedBox(width: 6),
                      Text('$hours:$minutes:$remainder',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

Widget _buildBufferingIndicator(VideoState videoState) {
  return Center(
    child: StreamBuilder<bool>(
      stream: videoState.widget.controller.player.stream.buffering,
      initialData: videoState.widget.controller.player.state.buffering,
      builder: (_, snapshot) {
        if (!(snapshot.data ?? false)) {
          return const SizedBox.shrink();
        }
        return const CircularProgressIndicator();
      },
    ),
  );
}

Widget buildPlayerGestureLayer(
  LiveRoomController controller, {
  bool enableQuickAccessLongPress = false,
}) {
  final useDesktopPan = Platform.isWindows || Platform.isLinux;
  return Positioned.fill(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: !useDesktopPan
          ? null
          : (details) {
              if (!_canUseDesktopVolumeDrag(
                  controller, details.localPosition)) {
                controller.desktopVolumeDragging = false;
                return;
              }
              controller.desktopVolumeDragging = true;
              controller.onVerticalDragStart(
                DragStartDetails(
                  globalPosition: details.globalPosition,
                  localPosition: details.localPosition,
                ),
              );
            },
      onPanUpdate: !useDesktopPan
          ? null
          : (details) {
              if (!controller.desktopVolumeDragging) {
                return;
              }
              controller.onVerticalDragUpdate(
                DragUpdateDetails(
                  globalPosition: details.globalPosition,
                  localPosition: details.localPosition,
                  delta: details.delta,
                  primaryDelta: details.delta.dy,
                ),
              );
            },
      onPanEnd: !useDesktopPan
          ? null
          : (details) {
              if (!controller.desktopVolumeDragging) {
                return;
              }
              controller.desktopVolumeDragging = false;
              controller.onVerticalDragEnd(
                DragEndDetails(
                  primaryVelocity: details.velocity.pixelsPerSecond.dy,
                  velocity: details.velocity,
                ),
              );
            },
      onPanCancel: !useDesktopPan
          ? null
          : () {
              if (!controller.desktopVolumeDragging) {
                return;
              }
              controller.desktopVolumeDragging = false;
              controller.onVerticalDragEnd(DragEndDetails());
            },
      onLongPress: !enableQuickAccessLongPress
          ? null
          : () {
              if (controller.lockControlsState.value) {
                return;
              }
              showQuickAccess(controller);
            },
      onVerticalDragStart:
          useDesktopPan ? null : controller.onVerticalDragStart,
      onVerticalDragUpdate:
          useDesktopPan ? null : controller.onVerticalDragUpdate,
      onVerticalDragEnd: useDesktopPan ? null : controller.onVerticalDragEnd,
      child: Obx(() => PlayerTapSurface(
            controlsVisible: () => controller.showControlsState.value,
            onTap: controller.onTap,
            onDoubleTap: controller.lockControlsState.value
                ? null
                : controller.onDoubleTap,
          )),
    ),
  );
}

bool _canUseDesktopVolumeDrag(
  LiveRoomController controller,
  Offset localPosition,
) {
  if (!(Platform.isWindows || Platform.isLinux)) {
    return false;
  }
  if (controller.lockControlsState.value && controller.fullScreenState.value) {
    return false;
  }
  if (!controller.showControlsState.value) {
    return false;
  }
  final width = Get.width;
  final height = Get.height;
  if (width <= 0 || height <= 0) {
    return false;
  }
  final inRightZone = localPosition.dx >= width * 0.72;
  final inMiddleZone =
      localPosition.dy >= height * 0.2 && localPosition.dy <= height * 0.8;
  return inRightZone && inMiddleZone;
}

Widget _controlBar({
  required bool visible,
  required Widget child,
  bool top = false,
}) {
  return Positioned(
    left: 0,
    right: 0,
    top: top ? 0 : null,
    bottom: top ? null : 0,
    child: PlayerControlTransition(
      visible: visible,
      hiddenOffset: Offset(0, top ? -6 : 6),
      child: child,
    ),
  );
}

bool _canInteractWithFullBar(LiveRoomController controller) =>
    controller.fullScreenState.value &&
    controller.showControlsState.value &&
    !controller.lockControlsState.value;

Widget buildFullTopBar(
  LiveRoomController controller, {
  required EdgeInsets padding,
}) {
  return Obx(() {
    final visible = controller.showControlsState.value &&
        !controller.lockControlsState.value;
    final detail = controller.detail.value;
    final title = detail?.title ?? "直播间";
    final userName = detail?.userName ?? "";
    final displayTitle = userName.isEmpty ? title : "$title - $userName";

    return _controlBar(
      top: true,
      visible: visible,
      // 拦截点击冒泡：避免点按钮时同一次 tap 冒泡到 gesture layer 的
      // onTap(controller.onTap) 触发控件显隐/rebuild，导致刚打开的弹窗被 pop。
      child: AdaptiveBar(
        native: NativeTopBar(
          title: title,
          subtitle: userName,
          overlay: true,
          insets: padding,
          visible: visible,
          canInteract: () => _canInteractWithFullBar(controller),
          backLabel: '退出全屏',
          onBack: controller.exitPlayerWindowMode,
          actions: [
            BarAction('截图', 'camera', controller.saveScreenshot),
            BarAction('快捷入口', 'list.bullet', () => showQuickAccess(controller)),
            if (controller.canStartInlineMultiRoom)
              BarAction('添加直播间并进入多开', 'rectangle.badge.plus',
                  controller.showAddToMultiRoomPanel),
            if (Platform.isAndroid || Platform.isIOS)
              BarAction('画中画', 'pip.enter', controller.enablePIP),
            BarAction(
                '播放器设置', 'gearshape', () => showPlayerSettings(controller)),
          ],
        ),
        fallback: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: SizedBox(
            height: 48 + padding.top,
            child: ColoredBox(
              color: Colors.transparent,
              child: Padding(
                padding: EdgeInsets.only(
                  left: padding.left + 32,
                  right: padding.right + 32,
                  top: padding.top,
                ),
                child: Row(
                  children: [
                    _buildFullscreenGlassIconButton(
                      tooltip: "退出全屏",
                      icon: Icons.arrow_back,
                      onPressed: () {
                        if (controller.smallWindowState.value) {
                          controller.exitSmallWindow();
                        } else {
                          controller.exitFull();
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildFullscreenGlassIconButton(
                      tooltip: "截图",
                      onPressed: controller.saveScreenshot,
                      icon: Icons.camera_alt_outlined,
                    ),
                    const SizedBox(width: 4),
                    _buildFullscreenGlassIconButton(
                      tooltip: "快捷入口",
                      onPressed: () => showQuickAccess(controller),
                      icon: Remix.play_list_2_line,
                    ),
                    if (controller.canStartInlineMultiRoom) ...[
                      const SizedBox(width: 4),
                      _buildFullscreenGlassIconButton(
                        tooltip: "添加直播间并进入多开",
                        onPressed: controller.showAddToMultiRoomPanel,
                        icon: Remix.play_list_add_line,
                      ),
                    ],
                    if (Platform.isAndroid || Platform.isIOS) ...[
                      const SizedBox(width: 4),
                      _buildFullscreenGlassIconButton(
                        tooltip: "画中画",
                        onPressed: controller.enablePIP,
                        icon: Icons.picture_in_picture,
                      ),
                    ],
                    const SizedBox(width: 4),
                    _buildFullscreenGlassIconButton(
                      tooltip: "播放器设置",
                      onPressed: () => showPlayerSettings(controller),
                      icon: Icons.more_horiz,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  });
}

// During the UIKit handshake a narrow full-screen player still lays
// out Flutter controls. Keep every action reachable, including at large scales.
Widget _playerFallbackRow({
  required List<Widget> leading,
  required List<Widget> trailing,
}) {
  return LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: leading),
            Row(mainAxisSize: MainAxisSize.min, children: trailing),
          ],
        ),
      ),
    ),
  );
}

// One platform view per row. Use the button's global frame to anchor
// the Flutter volume popover, including in compact layouts.
Widget _playerActionBar(
  LiveRoomController controller, {
  required bool fullscreen,
  required bool showStreamOptions,
  required bool visible,
  required Widget fallback,
}) {
  final muted = controller.mutedState.value;
  final danmaku = controller.showDanmakuState.value;
  return IosActionBar(
    playerOverlay: true,
    canInteract: () => fullscreen
        ? _canInteractWithFullBar(controller)
        : !controller.fullScreenState.value &&
            controller.showControlsState.value,
    padding:
        fullscreen ? EdgeInsets.zero : const EdgeInsets.fromLTRB(8, 0, 8, 8),
    floating: true,
    dark: true,
    eager: true,
    visible: visible,
    splitAt: 3,
    status: controller.liveDuration.value,
    statusLeading: true,
    actions: [
      IosAction('刷新直播间', 'arrow.clockwise', controller.refreshRoom),
      IosAction(
        danmaku ? '关闭弹幕' : '开启弹幕',
        danmaku ? 'text.bubble.fill' : 'text.bubble',
        () => controller.setDanmakuVisible(!controller.showDanmakuState.value),
        selected: danmaku,
      ),
      IosAction(
          '弹幕设置', 'slider.horizontal.3', () => showDanmakuSettings(controller)),
      if (muted)
        IosAction('取消静音', 'speaker.slash.fill', controller.toggleMute)
      else
        IosAction('调节音量', 'speaker.wave.2.fill', null,
            onAnchor: (rect) => controller.showVolumeSlider(null,
                keepAlive: true, anchor: rect)),
      if (showStreamOptions) ...[
        IosAction(
          controller.currentQualityInfo.value.isEmpty
              ? '画质'
              : controller.currentQualityInfo.value,
          'tv',
          () => showQualitesInfo(controller),
          showLabel: true,
        ),
        IosAction(
          controller.currentLineInfo.value.isEmpty
              ? '线路'
              : controller.currentLineInfo.value,
          'network',
          () => showLinesInfo(controller),
          showLabel: true,
        ),
      ],
      if (fullscreen)
        IosAction('退出全屏', 'arrow.down.right.and.arrow.up.left',
            controller.exitPlayerWindowMode)
      else
        IosAction('全屏', 'arrow.up.left.and.arrow.down.right',
            controller.enterFullScreen),
    ],
    fallback: fallback,
  );
}

Widget buildFullBottomBar(
  LiveRoomController controller, {
  required EdgeInsets padding,
  required GlobalKey volumeButtonKey,
}) {
  return Obx(() {
    final visible = controller.showControlsState.value &&
        !controller.lockControlsState.value;
    final showDanmaku = controller.showDanmakuState.value;

    return _controlBar(
      visible: visible,
      // 拦截点击冒泡，避免按钮 tap 触发 gesture layer 的 onTap 导致弹窗被 pop。
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: ColoredBox(
          color: Colors.transparent,
          child: Padding(
            padding: EdgeInsets.only(
              left: padding.left + 32,
              right: padding.right + 32,
              bottom: padding.bottom,
            ),
            child: _playerActionBar(
              controller,
              fullscreen: true,
              showStreamOptions: true,
              visible: visible,
              fallback: _playerFallbackRow(
                leading: [
                  _buildFullscreenGlassIconButton(
                    tooltip: "刷新直播间",
                    onPressed: controller.refreshRoom,
                    icon: Remix.refresh_line,
                  ),
                  const SizedBox(width: 4),
                  _buildFullscreenGlassIconButton(
                    tooltip: showDanmaku ? "关闭弹幕" : "开启弹幕",
                    onPressed: () {
                      controller.setDanmakuVisible(
                        !controller.showDanmakuState.value,
                      );
                    },
                    icon: ImageIcon(
                      AssetImage(
                        showDanmaku
                            ? 'assets/icons/icon_danmaku_close.png'
                            : 'assets/icons/icon_danmaku_open.png',
                      ),
                      size: 24,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _buildFullscreenGlassIconButton(
                    tooltip: "弹幕设置",
                    onPressed: () => showDanmakuSettings(controller),
                    icon: const ImageIcon(
                      AssetImage('assets/icons/icon_danmaku_setting.png'),
                      size: 24,
                      color: Colors.white,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      controller.liveDuration.value,
                      style: const TextStyle(fontSize: 14, color: Colors.white),
                    ),
                  ),
                ],
                trailing: [
                  _buildFullscreenGlassIconButton(
                    key: volumeButtonKey,
                    tooltip: controller.mutedState.value ? "取消静音" : "调节音量",
                    onPressed: () {
                      if (controller.mutedState.value) {
                        unawaited(controller.toggleMute());
                        return;
                      }
                      final context = volumeButtonKey.currentContext;
                      if (context == null) {
                        return;
                      }
                      controller.showVolumeSlider(context, keepAlive: true);
                    },
                    icon: Icon(
                      controller.mutedState.value
                          ? Icons.volume_off
                          : Icons.volume_up,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _buildFullscreenGlassTextButton(
                    text: controller.currentQualityInfo.value,
                    onPressed: () => showQualitesInfo(controller),
                  ),
                  const SizedBox(width: 4),
                  _buildFullscreenGlassTextButton(
                    text: controller.currentLineInfo.value,
                    onPressed: () => showLinesInfo(controller),
                  ),
                  const SizedBox(width: 4),
                  _buildFullscreenGlassIconButton(
                    tooltip: "退出全屏",
                    onPressed: () {
                      if (controller.smallWindowState.value) {
                        controller.exitSmallWindow();
                      } else {
                        controller.exitFull();
                      }
                    },
                    icon: Remix.fullscreen_exit_fill,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  });
}

Widget _buildFullscreenGlassIconButton({
  Key? key,
  required String tooltip,
  required Object icon,
  required VoidCallback onPressed,
}) {
  final iconWidget = icon is IconData
      ? Icon(icon, color: Colors.white, size: 22)
      : icon as Widget;
  return Tooltip(
    message: tooltip,
    child: GlassSurface(
      role: GlassSurfaceRole.platformViewControl,
      radius: 18,
      disablePlatformViewBackdrop: true,
      child: SizedBox(
        width: 40,
        height: 40,
        child: IconButton(
          key: key,
          tooltip: tooltip,
          onPressed: onPressed,
          icon: iconWidget,
        ),
      ),
    ),
  );
}

Widget _buildFullscreenGlassTextButton({
  required String text,
  required VoidCallback onPressed,
}) {
  return GlassSurface(
    role: GlassSurfaceRole.platformViewControl,
    radius: 18,
    disablePlatformViewBackdrop: true,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 14),
      ),
    ),
  );
}

Widget buildNormalBottomBar(
  LiveRoomController controller, {
  required bool isPortrait,
  required GlobalKey volumeButtonKey,
}) {
  return Obx(() {
    final showDanmaku = controller.showDanmakuState.value;
    return _controlBar(
      visible: controller.showControlsState.value,
      child: _playerActionBar(
        controller,
        fullscreen: false,
        showStreamOptions: !isPortrait,
        visible: controller.showControlsState.value,
        fallback: _playerFallbackRow(
          leading: [
            _buildFullscreenGlassIconButton(
              tooltip: "刷新直播间",
              onPressed: controller.refreshRoom,
              icon: Remix.refresh_line,
            ),
            _buildFullscreenGlassIconButton(
              tooltip: showDanmaku ? "关闭弹幕" : "开启弹幕",
              onPressed: () {
                controller.setDanmakuVisible(
                  !controller.showDanmakuState.value,
                );
              },
              icon: ImageIcon(
                AssetImage(
                  showDanmaku
                      ? 'assets/icons/icon_danmaku_close.png'
                      : 'assets/icons/icon_danmaku_open.png',
                ),
                size: 24,
                color: Colors.white,
              ),
            ),
            _buildFullscreenGlassIconButton(
              tooltip: "弹幕设置",
              onPressed: () => showDanmakuSettings(controller),
              icon: const ImageIcon(
                AssetImage('assets/icons/icon_danmaku_setting.png'),
                size: 24,
                color: Colors.white,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                controller.liveDuration.value,
                style: const TextStyle(fontSize: 14, color: Colors.white),
              ),
            ),
          ],
          trailing: [
            _buildCompactVolumeButton(
              controller,
              volumeButtonKey: volumeButtonKey,
            ),
            if (!isPortrait)
              _buildFullscreenGlassTextButton(
                text: controller.currentQualityInfo.value,
                onPressed: () => showQualitesInfo(controller),
              ),
            if (!isPortrait)
              _buildFullscreenGlassTextButton(
                text: controller.currentLineInfo.value,
                onPressed: () => showLinesInfo(controller),
              ),
            if (!Platform.isAndroid && !Platform.isIOS)
              _buildFullscreenGlassIconButton(
                tooltip: "小窗",
                onPressed: controller.enterSmallWindow,
                icon: Icons.picture_in_picture,
              ),
            _buildFullscreenGlassIconButton(
              tooltip: "全屏",
              onPressed: controller.enterFullScreen,
              icon: Remix.fullscreen_line,
            ),
          ],
        ),
      ),
    );
  });
}

Widget _buildCompactVolumeButton(
  LiveRoomController controller, {
  required GlobalKey volumeButtonKey,
}) {
  final muted = controller.mutedState.value;
  return _buildFullscreenGlassIconButton(
    key: volumeButtonKey,
    tooltip: muted ? "取消静音" : "调节音量",
    onPressed: () {
      if (muted) {
        unawaited(controller.toggleMute());
        return;
      }
      final context = volumeButtonKey.currentContext;
      if (context == null) {
        return;
      }
      controller.showVolumeSlider(
        context,
        keepAlive: true,
      );
    },
    icon: Icon(
      muted ? Remix.volume_mute_line : Remix.volume_up_line,
      size: 24,
      color: Colors.white,
    ),
  );
}

Widget _buildSideLockButton(
  LiveRoomController controller, {
  required EdgeInsets padding,
  required bool alignLeft,
}) {
  return Obx(() {
    return Positioned(
      top: 0,
      bottom: 0,
      left: alignLeft ? padding.left + 32 : null,
      right: alignLeft ? null : padding.right + 32,
      child: PlayerControlTransition(
        visible: _lockButtonVisible(controller),
        hiddenOffset: Offset(alignLeft ? -6 : 6, 0),
        // Bound the UIKit placeholder during transitions without stretching
        // the smaller Flutter fallback.
        child: LimitedBox(maxWidth: 44, child: buildLockButton(controller)),
      ),
    );
  });
}

Widget buildGestureTip(LiveRoomController controller) {
  return Obx(() {
    // 文案为空时不画：竖向手势按下的瞬间 showGestureTip 就为 true，而
    // gestureTipText 要等第一次 drag update 才有值；音量还有 5 档取整的
    // lastVolume 早退，落在同一档时整段手势都不会写文案。此时若照画，
    // 就是一个只有 padding 的深色圆角块悬在画面正中。
    if (!controller.showGestureTip.value ||
        controller.gestureTipText.value.isEmpty) {
      return const SizedBox.shrink();
    }
    return Center(
      child: GlassSurface(
        role: GlassSurfaceRole.platformViewControl,
        radius: 12,
        disablePlatformViewBackdrop: true,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            controller.gestureTipText.value,
            style: const TextStyle(fontSize: 18, color: Colors.white),
          ),
        ),
      ),
    );
  });
}

Widget buildDanmuView(BuildContext context, LiveRoomController controller,
    {VideoState? videoState}) {
  var padding = controller.fullScreenState.value
      ? _fullScreenControlPadding(context)
      : MediaQuery.of(context).padding;
  // 平板（短边 ≥ 600）横屏全屏时顶部有系统栏，弹幕整体往下移固定距离，
  // 避开状态栏、视觉上往屏幕中间靠。手机/竖屏不受影响。
  final tabletLandscapeFullscreen = controller.fullScreenState.value &&
      MediaQuery.orientationOf(context) == Orientation.landscape &&
      MediaQuery.sizeOf(context).shortestSide >=
          PlatformUtils.multiRoomMinShortestSide;
  final extraTopInset = tabletLandscapeFullscreen ? 32.0 : 0.0;
  return Positioned.fill(
    top: padding.top + extraTopInset,
    bottom: padding.bottom,
    child: Obx(
      () {
        if (!controller.videoPresentationEnabled) {
          return const SizedBox.shrink();
        }
        controller.danmakuViewVersion.value;
        final maxVisible = AppSettingsController.instance.danmuMaxVisible.value;
        return Offstage(
          offstage: !controller.showDanmakuState.value,
          child: Padding(
            padding: controller.fullScreenState.value
                ? EdgeInsets.only(
                    top: AppSettingsController.instance.danmuTopMargin.value,
                    bottom:
                        AppSettingsController.instance.danmuBottomMargin.value,
                  )
                : EdgeInsets.zero,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewportHeight = constraints.maxHeight > 0
                    ? constraints.maxHeight
                    : MediaQuery.sizeOf(context).height;
                controller.updateDanmakuViewportHeight(viewportHeight);
                final settings = AppSettingsController.instance;
                final resolvedLineCount = settings.resolveDanmuTargetLineCount(
                  viewportHeight: viewportHeight,
                  area: settings.danmuArea.value,
                  fontSize: settings.danmuSize.value,
                  lineCount: settings.danmuLineCount.value,
                );
                final hideDanmu = resolvedLineCount <= 0;
                if (videoState != null) {
                  controller.recording.videoRect = () {
                    if (!context.mounted || !videoState.mounted) return null;
                    final root = videoState.context.findRenderObject();
                    final overlay = context.findRenderObject();
                    final source =
                        videoState.widget.controller.notifier.value?.rect.value;
                    if (root is! RenderBox ||
                        overlay is! RenderBox ||
                        !root.hasSize ||
                        source == null ||
                        source.isEmpty) {
                      return null;
                    }
                    final params = videoState.videoViewParametersNotifier.value;
                    return recordingVideoRect(
                      source: Size(
                          params.aspectRatio == null
                              ? source.width
                              : source.height * params.aspectRatio!,
                          source.height),
                      viewport: root.size,
                      fit: params.fit,
                      alignment: params.alignment,
                      danmakuOrigin: root
                          .globalToLocal(overlay.localToGlobal(Offset.zero)),
                    );
                  };
                }
                return DanmakuScreen(
                  captureController: controller.recording.capture,
                  key: controller.globalDanmuKey,
                  createdController: controller.initDanmakuController,
                  option: DanmakuOption(
                    maxVisibleCount: maxVisible,
                    fontSize: settings.danmuSize.value,
                    fontFamily: Platform.isWindows ? "Microsoft YaHei" : null,
                    area: settings.resolveDanmuEffectiveArea(
                      viewportHeight: viewportHeight,
                      area: settings.danmuArea.value,
                      fontSize: settings.danmuSize.value,
                      lineCount: settings.danmuLineCount.value,
                    ),
                    lineHeight: settings.resolveDanmuLineHeight(
                      viewportHeight: viewportHeight,
                      area: settings.danmuArea.value,
                      fontSize: settings.danmuSize.value,
                      lineCount: settings.danmuLineCount.value,
                    ),
                    duration: settings.danmuSpeed.value.toInt(),
                    opacity: settings.danmuOpacity.value,
                    fontWeight: settings.danmuFontWeight.value,
                    hideTop: hideDanmu,
                    hideBottom: hideDanmu,
                    hideScroll: hideDanmu,
                    hideSpecial: hideDanmu,
                  ),
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

Future<void> showLinesInfo(LiveRoomController controller) async {
  if (IosPanel.available) {
    final room = '${controller.site.id}/${controller.roomId}';
    final result = await IosPanel.show(
      title: '线路选择',
      kind: controller.useBottomSheetPlayerMenus ? 'sheet' : 'side',
      tag: controller.useBottomSheetPlayerMenus ? 'playerSheet' : 'playerSide',
      items: [
        for (var i = 0; i < controller.playUrls.length; i++)
          {
            'id': '$i',
            'label': controller.lineDisplayName(i),
            'selected': controller.currentLineIndex == i
          },
      ],
    );
    if (result.handled) {
      final index = int.tryParse(result.action ?? '');
      if (index != null &&
          index >= 0 &&
          room == '${controller.site.id}/${controller.roomId}' &&
          index < controller.playUrls.length) {
        controller.changePlayLine(index);
      }
      return;
    }
  }
  if (controller.useBottomSheetPlayerMenus) {
    controller.showPlayUrlsSheet();
    return;
  }
  Utils.showRightDialog(
    title: "线路选择",
    useSystem: false,
    child: ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: controller.playUrls.length,
      itemBuilder: (_, i) {
        return ListTile(
          selected: controller.currentLineIndex == i,
          title: Text.rich(
            TextSpan(
              text: "线路${i + 1}",
              children: [
                WidgetSpan(
                    child: Container(
                  decoration: BoxDecoration(
                    borderRadius: AppStyle.radius4,
                    border: Border.all(
                      color: Colors.grey,
                    ),
                  ),
                  padding: AppStyle.edgeInsetsH4,
                  margin: AppStyle.edgeInsetsL8,
                  child: Text(
                    liveRoomLineProtocolLabel(controller.playUrls[i]),
                    style: const TextStyle(
                      fontSize: 12,
                    ),
                  ),
                )),
              ],
            ),
            style: const TextStyle(fontSize: 14),
          ),
          minLeadingWidth: 16,
          onTap: () {
            Utils.hideRightDialog();
            //controller.currentLineIndex = i;
            //controller.setPlayer();
            controller.changePlayLine(i);
          },
        );
      },
    ),
  );
}

Future<void> showQualitesInfo(LiveRoomController controller) async {
  if (IosPanel.available) {
    final room = '${controller.site.id}/${controller.roomId}';
    final result = await IosPanel.show(
      title: '切换清晰度',
      kind: controller.useBottomSheetPlayerMenus ? 'sheet' : 'side',
      tag: controller.useBottomSheetPlayerMenus ? 'playerSheet' : 'playerSide',
      items: [
        if (controller.qualityComparisonInfo case final comparison?)
          {
            'id': 'current',
            'label': '当前画质',
            'subtitle': comparison,
            'kind': 'info'
          },
        {
          'id': '-1',
          'label': '自动',
          'subtitle': '根据网络与设备情况自动调整',
          'selected': !controller.qualityLocked.value
        },
        for (var i = 0; i < controller.qualites.length; i++)
          {
            'id': '$i',
            'label': controller.qualites[i].quality,
            'selected':
                controller.qualityLocked.value && controller.currentQuality == i
          },
      ],
    );
    if (result.handled) {
      final index = int.tryParse(result.action ?? '');
      if (!controller.isClosed &&
          index != null &&
          room == '${controller.site.id}/${controller.roomId}') {
        controller.selectQuality(index);
      }
      return;
    }
  }
  if (controller.useBottomSheetPlayerMenus) {
    controller.showQualitySheet();
    return;
  }
  Utils.showRightDialog(
    title: "清晰度",
    useSystem: false,
    child: ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: controller.qualites.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return ListTile(
            selected: !controller.qualityLocked.value,
            title: const Text("自动", style: TextStyle(fontSize: 14)),
            subtitle: const Text("根据网络与设备情况自动调整"),
            minLeadingWidth: 16,
            onTap: () {
              Utils.hideRightDialog();
              unawaited(controller.useAutomaticQuality());
            },
          );
        }
        var item = controller.qualites[i - 1];
        return ListTile(
          selected: controller.qualityLocked.value &&
              controller.currentQuality == i - 1,
          title: Text(
            item.quality,
            style: const TextStyle(fontSize: 14),
          ),
          minLeadingWidth: 16,
          onTap: () {
            Utils.hideRightDialog();
            controller.markQualitySelectionAsManual();
            controller.qualityLocked.value = true;
            controller.currentQuality = i - 1;
            controller.saveQualityMemory();
            controller.getPlayUrl();
          },
        );
      },
    ),
  );
}

Future<void> showDanmakuSettings(LiveRoomController controller) async {
  if (await showNativeDanmakuPanel(controller)) return;
  if (controller.isClosed) return;
  if (controller.useBottomSheetPlayerMenus) {
    controller.showDanmuSettingsSheet();
    return;
  }
  Utils.showRightDialog(
    title: "弹幕设置",
    width: 400,
    useSystem: false,
    child: ListView(
      padding: AppStyle.edgeInsetsA12,
      children: [
        DanmuSettingsView(
          danmakuController: controller.danmakuController,
          siteId: controller.site.id,
          previewViewportHeight: controller.danmakuViewportHeight.value,
        ),
      ],
    ),
  );
}

Future<void> showPlayerSettings(LiveRoomController controller) async {
  if (!controller.videoPresentationEnabled) {
    SmartDialog.showToast('请先返回视频');
    return;
  }
  if (IosPanel.available) {
    final settings = AppSettingsController.instance;
    final room = '${controller.site.id}/${controller.roomId}';
    bool valid() =>
        !controller.isClosed &&
        room == '${controller.site.id}/${controller.roomId}';
    final recording = controller.recording;
    final requested = recording.requested;
    final result = await IosPanel.show(
      title: '播放设置',
      cancel: '完成',
      kind: controller.useBottomSheetPlayerMenus ? 'sheet' : 'side',
      tag: controller.useBottomSheetPlayerMenus ? 'playerSheet' : 'playerSide',
      width: 380,
      items: [
        {
          'id': 'record',
          'label': recording.requested ? '停止录制' : '录制直播',
          'enabled': !recording.busy || recording.requested,
          'symbol': 'record.circle',
          if (recording.waitingToResume) 'subtitle': '等待播放恢复，点击取消续录',
        },
        if (controller.supportsDouyinDualScreenLayout)
          {
            'id': 'layout',
            'kind': 'segments',
            'label': '抖音双屏布局',
            'labels':
                LivePlayerLayoutMode.values.map((mode) => mode.label).toList(),
            'value': settings.dualScreenLayoutMode.value.index,
          },
        {
          'id': 'scale',
          'kind': 'segments',
          'label': '画面尺寸',
          'labels': ['适应', '拉伸', '铺满', '16:9', '4:3'],
          'value': settings.scaleMode.value
        },
        {
          'id': 'line',
          'kind': 'toggle',
          'label': '自动选择最快线路',
          'value': settings.autoSelectFastestLine.value
        },
        {
          'id': 'rotate',
          'kind': 'toggle',
          'label': '全屏自动横屏',
          'value': settings.fullScreenForceLandscape.value
        },
      ],
      onChange: (id, value) {
        if (!valid()) return;
        switch (id) {
          case 'layout'
              when value is int &&
                  value >= 0 &&
                  value < LivePlayerLayoutMode.values.length:
            controller
                .setDualScreenLayoutMode(LivePlayerLayoutMode.values[value]);
          case 'scale' when value is int && value >= 0 && value <= 4:
            settings.setScaleMode(value);
            controller.updateScaleMode();
          case 'line' when value is bool:
            settings.setAutoSelectFastestLine(value);
          case 'rotate' when value is bool:
            settings.setFullScreenForceLandscape(value);
        }
      },
    );
    if (!valid()) return;
    if (result.handled) {
      final context = Get.context;
      if (result.action == 'record' &&
          recording.requested == requested &&
          context != null &&
          context.mounted) {
        await recording.toggle(context);
      }
      return;
    }
  }
  if (controller.useBottomSheetPlayerMenus) {
    controller.showPlayerSettingsSheet();
    return;
  }
  Utils.showRightDialog(
    title: "设置",
    width: 320,
    useSystem: false,
    child: Obx(
      () => ListView(
        padding: AppStyle.edgeInsetsV12,
        children: [
          RecordingMenuTile(
            recording: controller.recording,
            closeMenu: Utils.hideRightDialog,
          ),
          if (controller.supportsDouyinDualScreenLayout) ...[
            Padding(
              padding: AppStyle.edgeInsetsH16.copyWith(top: 8, bottom: 4),
              child: const Text(
                "抖音双屏布局",
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            RadioGroup<LivePlayerLayoutMode>(
              groupValue:
                  AppSettingsController.instance.dualScreenLayoutMode.value,
              onChanged: (mode) {
                if (mode != null) {
                  controller.setDualScreenLayoutMode(mode);
                }
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: LivePlayerLayoutMode.values
                    .map(
                      (mode) => RadioListTile<LivePlayerLayoutMode>(
                        value: mode,
                        contentPadding: AppStyle.edgeInsetsH4,
                        title: Text(mode.label),
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                    .toList(),
              ),
            ),
            AppStyle.divider,
          ],
          Padding(
            padding: AppStyle.edgeInsetsH16,
            child: Text(
              "画面尺寸",
              style: Get.textTheme.titleMedium,
            ),
          ),
          RadioGroup<int>(
            groupValue: AppSettingsController.instance.scaleMode.value,
            onChanged: (e) {
              AppSettingsController.instance.setScaleMode(e ?? 0);
              controller.updateScaleMode();
            },
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile(
                  value: 0,
                  contentPadding: AppStyle.edgeInsetsH4,
                  title: Text("适应"),
                  visualDensity: VisualDensity.compact,
                ),
                RadioListTile(
                  value: 1,
                  contentPadding: AppStyle.edgeInsetsH4,
                  title: Text("拉伸"),
                  visualDensity: VisualDensity.compact,
                ),
                RadioListTile(
                  value: 2,
                  contentPadding: AppStyle.edgeInsetsH4,
                  title: Text("铺满"),
                  visualDensity: VisualDensity.compact,
                ),
                RadioListTile(
                  value: 3,
                  contentPadding: AppStyle.edgeInsetsH4,
                  title: Text("16:9"),
                  visualDensity: VisualDensity.compact,
                ),
                RadioListTile(
                  value: 4,
                  contentPadding: AppStyle.edgeInsetsH4,
                  title: Text("4:3"),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          AppStyle.divider,
          SettingsSwitch(
            value: AppSettingsController.instance.autoSelectFastestLine.value,
            onChanged: (e) {
              AppSettingsController.instance.setAutoSelectFastestLine(e);
            },
            title: "自动选择最快线路",
            subtitle: "多线路时测延迟选最快的播放",
            leading: const Icon(Icons.speed),
          ),
          SettingsSwitch(
            value:
                AppSettingsController.instance.fullScreenForceLandscape.value,
            onChanged: (e) {
              AppSettingsController.instance.setFullScreenForceLandscape(e);
            },
            title: "全屏自动横屏",
            subtitle: "默认跟随视频方向；开启后竖屏直播也会强制横屏",
            leading: const Icon(Icons.screen_rotation),
          ),
        ],
      ),
    ),
  );
}

Future<void> showQuickAccess(
  LiveRoomController controller, {
  bool openDiagnostics = false,
}) async {
  final keys = controller.enabledQuickAccessKeys;
  if (!openDiagnostics && keys.isEmpty) {
    SmartDialog.showToast("没有东西可展示");
    return;
  }
  final fullscreen = controller.fullScreenState.value;
  if (!fullscreen &&
      !openDiagnostics &&
      keys.length == 1 &&
      keys.single != "network_diagnostics") {
    _openQuickAccessItem(controller, keys.single);
    return;
  }
  if (showNativeLiveRoomPanel(
    controller,
    initialItem: openDiagnostics
        ? 'network_diagnostics'
        : fullscreen && keys.length == 1
            ? keys.single
            : null,
    quickAccessBack: !openDiagnostics,
  )) {
    return;
  }
  final panel = LiveRoomQuickAccessPanel(
    controller: controller,
    initialDiagnostics: openDiagnostics,
    onOpenItem: fullscreen
        ? null
        : (key) => _openQuickAccessItemFromPanel(controller, key),
    onClose: controller.useBottomSheetPlayerMenus
        ? () => Get.back()
        : Utils.hideRightDialog,
    isBottomSheet: controller.useBottomSheetPlayerMenus,
  );
  if (controller.useBottomSheetPlayerMenus) {
    Utils.showBottomSheet(
      title: "快捷入口",
      maxHeightFactor: 0.85,
      showHeader: false,
      child: panel,
    );
    return;
  }

  Utils.showRightDialog(
    title: "快捷入口",
    width: 420,
    useSystem: false,
    showHeader: false,
    child: panel,
  );
}

Future<void> _openQuickAccessItemFromPanel(
  LiveRoomController controller,
  String key,
) async {
  if (controller.useBottomSheetPlayerMenus) {
    Get.back();
    await Future<void>.delayed(Duration.zero);
    _openQuickAccessItem(controller, key);
    return;
  }
  await Utils.switchRightDialog(() async {
    _openQuickAccessItem(controller, key);
  });
}

void _openQuickAccessItem(LiveRoomController controller, String key) {
  switch (key) {
    case "follow":
      showFollowUser(controller);
      break;
    case "history":
      controller.openHistoryPage();
      break;
    case "recommendation":
      controller.openCategoryRecommendation();
      break;
    case "contribution_rank":
      controller.showContributionRankSheet();
      break;
  }
}

Future<void> showFollowUser(LiveRoomController controller) async {
  if (showNativeLiveRoomPanel(controller, initialItem: 'follow')) return;
  if (controller.useBottomSheetPlayerMenus) {
    controller.showFollowUserSheet();
    return;
  }

  Utils.showRightDialog(
    title: "关注列表",
    width: 400,
    useSystem: false,
    child: controller.buildFollowUserSelection(
      onClose: Utils.hideRightDialog,
      scrollController: controller.liveRoomFollowDialogScrollController,
      enableHoldPreview: true,
    ),
  );
}

class PlayerSuperChatCard extends StatefulWidget {
  final LiveSuperChatMessage message;
  final VoidCallback onExpire;
  final int duration;
  final VoidCallback? onUserTap;
  final VoidCallback? onUserLongPress;
  const PlayerSuperChatCard(
      {required this.message,
      required this.onExpire,
      required this.duration,
      this.onUserTap,
      this.onUserLongPress,
      Key? key})
      : super(key: key);
  @override
  State<PlayerSuperChatCard> createState() => _PlayerSuperChatCardState();
}

class _PlayerSuperChatCardState extends State<PlayerSuperChatCard> {
  Timer? timer;
  late int countdown;
  @override
  void initState() {
    super.initState();
    _restartCountdown();
  }

  void _restartCountdown() {
    timer?.cancel();
    countdown = widget.duration;
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (countdown <= 1) {
        widget.onExpire();
        timer?.cancel();
        return;
      }
      setState(() {
        countdown = (countdown - 1).clamp(0, 1 << 30).toInt();
      });
    });
  }

  @override
  void didUpdateWidget(covariant PlayerSuperChatCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message != widget.message ||
        oldWidget.duration != widget.duration) {
      _restartCountdown();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: 0.65,
      child: SuperChatCard(
        widget.message,
        onExpire: () {},
        customCountdown: countdown,
        onUserTap: widget.onUserTap,
        onUserLongPress: widget.onUserLongPress,
      ),
    );
  }
}

class LocalDisplaySC {
  LiveSuperChatMessage sc;
  final DateTime expireAt;
  final int duration;
  LocalDisplaySC(this.sc, this.expireAt, this.duration);

  String get fingerprint {
    final id = sc.id?.trim();
    if (id != null && id.isNotEmpty) {
      return "id:$id";
    }
    return "${sc.userName}|${sc.message}|${sc.price}|${sc.startTime.millisecondsSinceEpoch}";
  }
}

class PlayerSuperChatOverlay extends StatefulWidget {
  final LiveRoomController controller;
  const PlayerSuperChatOverlay({required this.controller, Key? key})
      : super(key: key);
  @override
  State<PlayerSuperChatOverlay> createState() => _PlayerSuperChatOverlayState();
}

class _PlayerSuperChatOverlayState extends State<PlayerSuperChatOverlay> {
  final List<LocalDisplaySC> _displayed = [];
  final Map<LocalDisplaySC, Timer> _timers = {};
  late Worker _worker;

  String _fingerprintOf(LiveSuperChatMessage sc) {
    final id = sc.id?.trim();
    if (id != null && id.isNotEmpty) {
      return "id:$id";
    }
    return "${sc.userName}|${sc.message}|${sc.price}|${sc.startTime.millisecondsSinceEpoch}";
  }

  void _removeLocalSC(LocalDisplaySC localSC) {
    _displayed.remove(localSC);
    _timers.remove(localSC)?.cancel();
  }

  void _addSC(LiveSuperChatMessage sc, {int? customSeconds}) {
    final fingerprint = _fingerprintOf(sc);
    int showSeconds = (customSeconds ?? 15).clamp(1, 1 << 30).toInt();
    final currentIndex = _displayed.indexWhere(
      (e) => e.fingerprint == fingerprint,
    );
    if (currentIndex >= 0) {
      final current = _displayed[currentIndex];
      current.sc = sc;
      setState(() {});
      return;
    }
    final expireAt = DateTime.now().add(Duration(seconds: showSeconds));
    final localSC = LocalDisplaySC(sc, expireAt, showSeconds);
    _displayed.add(localSC);
    _timers[localSC] = Timer(Duration(seconds: showSeconds), () {
      setState(() {
        _removeLocalSC(localSC);
      });
    });
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    // 初始化时先把仍在有效期内的头条恢复到播放器悬浮层里。
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var sc in widget.controller.superChats) {
      int remain = (sc.endTime.millisecondsSinceEpoch - now) ~/ 1000;
      if (remain > 0) {
        _addSC(sc, customSeconds: remain < 15 ? remain : 15);
      }
    }
    // 监听头条列表变化，同步更新悬浮展示队列。
    _worker =
        ever<List<LiveSuperChatMessage>>(widget.controller.superChats, (list) {
      for (var sc in list) {
        final remain = sc.endTime.difference(DateTime.now()).inSeconds;
        _addSC(sc, customSeconds: remain > 0 && remain < 15 ? remain : 15);
      }
      final latestFingerprints = list.map(_fingerprintOf).toSet();
      for (final localSC in _displayed.toList()) {
        if (!latestFingerprints.contains(localSC.fingerprint)) {
          _removeLocalSC(localSC);
        }
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _worker.dispose();
    for (var t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _displayed.toList()
      ..sort((a, b) => a.sc.endTime.compareTo(b.sc.endTime));
    if (AppSettingsController.instance.superChatSortDesc.value) {
      sorted.replaceRange(0, sorted.length, sorted.reversed);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var localSC in sorted)
          Padding(
            key: ValueKey(localSC.fingerprint),
            padding: const EdgeInsets.only(bottom: 12),
            child: SizedBox(
              width: 240,
              child: PlayerSuperChatCard(
                key: ValueKey(localSC.fingerprint),
                message: localSC.sc,
                onExpire: () {
                  setState(() {
                    _removeLocalSC(localSC);
                  });
                },
                duration: localSC.duration,
                onUserTap: () => widget.controller.showUserActions(
                  localSC.sc.userName,
                  messageContent: localSC.sc.message,
                ),
                onUserLongPress: () =>
                    widget.controller.copyUserName(localSC.sc.userName),
              ),
            ),
          ),
      ],
    );
  }
}
