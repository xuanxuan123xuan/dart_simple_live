import 'dart:io';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/player/native_player_volume.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_player_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_tile_gesture_surface.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/chat_message_item.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/immersive_volume_slider.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/player_view_gate.dart';

final Expando<Map<String, GlobalKey<_MultiRoomTileState>>>
    _tileKeysByController =
    Expando<Map<String, GlobalKey<_MultiRoomTileState>>>();

GlobalKey<_MultiRoomTileState> _tileKeyFor(
  MultiRoomController controller,
  String roomKey,
) {
  final keys = _tileKeysByController[controller] ??=
      <String, GlobalKey<_MultiRoomTileState>>{};
  return keys.putIfAbsent(
    roomKey,
    () => GlobalKey<_MultiRoomTileState>(
      debugLabel: 'multi-room-tile-$roomKey',
    ),
  );
}

class MultiRoomPage extends GetView<MultiRoomController> {
  const MultiRoomPage({super.key});

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: controller.toggleOverlay,
        child: Stack(
          children: [
            // 画面网格：顶部留出系统栏高度，避免第一行格子（及其弹幕）
            // 与状态栏重叠。多开页面无 AppBar、全屏黑底。
            Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.viewPaddingOf(context).top,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => Obx(
                  () {
                    final rooms = controller.rooms.toList();
                    if (rooms.isEmpty) {
                      return const _CenterText("没有可播放的直播间");
                    }
                    final gap = AppSettingsController
                        .instance.effectiveMultiRoomGap
                        .toDouble();
                    final mainSubLayoutActive =
                        controller.isMainSubLayoutActive;
                    final chatPanelRatio = controller.chatPanelRatio.value;
                    // 双击聚焦模式：只显示单个直播间全屏。
                    final focusKey = controller.focusedRoomKey.value;
                    if (focusKey != null) {
                      final idx = rooms.indexWhere((r) => r.key == focusKey);
                      if (idx >= 0) {
                        return Padding(
                          padding: EdgeInsets.all(gap),
                          child: _tileAt(idx, rooms),
                        );
                      }
                    }
                    final showChat = AppSettingsController
                            .instance.multiRoomShowChatPanel.value &&
                        (rooms.length == 2 || rooms.length == 3);
                    if (showChat) {
                      return _buildChatPanelLayout(
                        rooms,
                        constraints,
                        gap,
                        mainSubLayoutActive: mainSubLayoutActive,
                        chatPanelRatio: chatPanelRatio,
                      );
                    }
                    if (mainSubLayoutActive) {
                      return _buildMainSubRoomLayout(rooms, gap);
                    }
                    final columns = _bestColumnCount(
                      rooms.length,
                      constraints.maxWidth,
                      constraints.maxHeight,
                      gap,
                    );
                    final rows = (rooms.length / columns).ceil();
                    return Padding(
                      padding: EdgeInsets.all(gap),
                      child: Column(
                        children: [
                          for (var row = 0; row < rows; row += 1) ...[
                            if (row > 0) SizedBox(height: gap),
                            Expanded(
                              child: Row(
                                children: [
                                  for (var col = 0;
                                      col < columns;
                                      col += 1) ...[
                                    if (col > 0) SizedBox(width: gap),
                                    Expanded(
                                      child:
                                          _tileAt(row * columns + col, rooms),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            // 顶部覆盖层：点击画面切换显隐，8 秒自动隐藏，尺寸与播放器全屏控件一致
            Obx(
              () => AnimatedPositioned(
                left: 0,
                right: 0,
                top: controller.showOverlay.value
                    ? 0
                    : -(56 + MediaQuery.of(context).viewPadding.top),
                duration: const Duration(milliseconds: 200),
                child: AdaptiveBar(
                  native: _nativeTopBar(context),
                  fallback: ExcludeSemantics(
                    excluding: !controller.showOverlay.value,
                    child: IgnorePointer(
                      ignoring: !controller.showOverlay.value,
                      child: _flutterTopBar(context),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    // GetX checks popDisposition before beginning its interactive iOS pop.
    return Obx(() => PopScope(
          canPop: controller.focusedRoomKey.value == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop &&
                IosNativeTabs.unobstructed &&
                controller.focusedRoomKey.value != null) {
              controller.exitFocus();
            }
          },
          child: page,
        ));
  }

  Widget _nativeTopBar(BuildContext context) {
    final focused = controller.focusedRoomKey.value != null;
    final count = controller.rooms.length;
    final bandwidth = controller.totalBandwidthMbps.value;
    final quality = controller.adaptiveQualityStatus.value;
    final split = controller.mainSubLayout.value;
    final paused = controller.allPaused.value;
    final refreshing = controller.isRefreshingAll.value;
    return NativeTopBar(
      title: focused ? '聚焦中（$count）' : '多开同屏（$count）',
      subtitle: [
        if (quality.isNotEmpty) quality,
        if (bandwidth != null) '${bandwidth.toStringAsFixed(1)} Mbps',
      ].join(' · '),
      overlay: true,
      insets: MediaQuery.viewPaddingOf(context),
      visible: controller.showOverlay.value,
      canInteract: () =>
          controller.showOverlay.value &&
          focused == (controller.focusedRoomKey.value != null),
      backLabel: focused ? '退出聚焦' : '返回',
      actions: [
        if (focused)
          BarAction(
              '转到单直播间',
              'arrow.up.right.square',
              controller.openingSingleRoom.value
                  ? null
                  : controller.openFocusedRoomAsSingle),
        BarAction('加入直播间', 'plus',
            controller.canAddRoom ? () => _showAddRoomSheet(context) : null),
        if (controller.canToggleMainSubLayout && !focused)
          BarAction(
              split ? '切换为均分布局' : '切换为 1+${count - 1} 主次布局',
              split ? 'rectangle.split.2x1' : 'square.grid.2x2',
              controller.toggleMainSubLayout,
              selected: split),
        BarAction(paused ? '全部继续' : '全部暂停', paused ? 'play' : 'pause',
            controller.toggleAllPaused),
        BarAction('全部静音', 'speaker.slash', controller.muteAll),
        BarAction(
            refreshing ? '正在刷新 ${controller.refreshProgress.value}' : '全部刷新',
            'arrow.clockwise',
            refreshing ? null : controller.refreshAllRooms),
      ],
    );
  }

  Widget _flutterTopBar(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        // 拦截点击，避免冒泡到外层 GestureDetector 触发 toggleOverlay
        // （那会导致页面 rebuild，弹窗刚打开就被 pop）。
        onTap: () {},
        child: GlassSurface(
          role: GlassSurfaceRole.platformViewControl,
          radius: 0,
          disablePlatformViewBackdrop: true,
          fallbackColor: Colors.black.withAlpha(160),
          child: Container(
            height: 56 + MediaQuery.of(context).viewPadding.top,
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: MediaQuery.of(context).viewPadding.top,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.transparent, Colors.black87],
              ),
            ),
            child: Row(
              spacing: 4,
              children: [
                IconButton(
                  tooltip: "返回",
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Obx(
                    () => Text(
                      controller.focusedRoomKey.value != null
                          ? "聚焦中"
                          : "多开同屏（${controller.rooms.length}）",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 18),
                    ),
                  ),
                ),
                if (controller.adaptiveQualityStatus.value.isNotEmpty ||
                    controller.totalBandwidthMbps.value != null)
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      [
                        if (controller.adaptiveQualityStatus.value.isNotEmpty)
                          controller.adaptiveQualityStatus.value,
                        if (controller.totalBandwidthMbps.value != null)
                          "${controller.totalBandwidthMbps.value!.toStringAsFixed(1)} Mbps",
                      ].join(" · "),
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                if (controller.focusedRoomKey.value != null)
                  IconButton(
                    tooltip: "转到单直播间",
                    onPressed: controller.openingSingleRoom.value
                        ? null
                        : controller.openFocusedRoomAsSingle,
                    icon: const Icon(Icons.open_in_new, color: Colors.white),
                  ),
                IconButton(
                  tooltip: "加入直播间",
                  onPressed: controller.canAddRoom
                      ? () => _showAddRoomSheet(context)
                      : null,
                  icon: Icon(
                    Remix.play_list_add_line,
                    color:
                        controller.canAddRoom ? Colors.white : Colors.white38,
                  ),
                ),
                if (controller.canToggleMainSubLayout &&
                    controller.focusedRoomKey.value == null)
                  IconButton(
                    tooltip: controller.mainSubLayout.value
                        ? "切换为均分布局"
                        : "切换为 1+${controller.rooms.length - 1} 主次布局",
                    onPressed: controller.toggleMainSubLayout,
                    icon: Icon(
                      controller.mainSubLayout.value
                          ? Icons.view_column_outlined
                          : Icons.grid_view_outlined,
                      color: controller.mainSubLayout.value
                          ? Colors.amber
                          : Colors.white,
                    ),
                  ),
                IconButton(
                  tooltip: controller.allPaused.value ? "全部继续" : "全部暂停",
                  onPressed: controller.toggleAllPaused,
                  icon: Icon(
                    controller.allPaused.value ? Icons.play_arrow : Icons.pause,
                    color: Colors.white,
                  ),
                ),
                IconButton(
                  tooltip: "全部静音",
                  onPressed: controller.muteAll,
                  icon: const Icon(Remix.volume_mute_line, color: Colors.white),
                ),
                IconButton(
                  tooltip: controller.isRefreshingAll.value
                      ? "正在刷新 ${controller.refreshProgress.value}"
                      : "全部刷新",
                  onPressed: controller.isRefreshingAll.value
                      ? null
                      : controller.refreshAllRooms,
                  icon: controller.isRefreshingAll.value
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Remix.refresh_line, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildMainSubRoomLayout(
    List<MultiRoomItem> rooms,
    double gap,
  ) {
    return Padding(
      padding: EdgeInsets.all(gap),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final contentWidth = constraints.maxWidth - gap;
          final sideWidth = _mainSubSideWidth(contentWidth);
          final mainWidth =
              (contentWidth - sideWidth).clamp(0.0, double.infinity).toDouble();
          return Row(
            children: [
              SizedBox(
                width: mainWidth,
                child: _tileAt(0, rooms, loadDanmaku: true),
              ),
              SizedBox(width: gap),
              SizedBox(
                width: sideWidth,
                child: Column(
                  children: [
                    for (var i = 1; i < rooms.length; i += 1) ...[
                      if (i > 1) SizedBox(height: gap),
                      Expanded(
                        child: _tileAt(i, rooms, loadDanmaku: false),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _tileAt(int index, List<MultiRoomItem> rooms,
      {bool loadDanmaku = true}) {
    // 最后一行可能不满，空位留空白占位以保持每格等宽。
    if (index >= rooms.length) {
      return const SizedBox.shrink();
    }
    final room = rooms[index];
    final playerController = controller.playerFor(room);
    final tile = _MultiRoomTile(
      key: _tileKeyFor(controller, room.key),
      item: room,
      controller: playerController,
      onRemove: () => controller.removeRoom(room),
      onSetMain: () => controller.setMainRoom(room.key),
      onTogglePaused: () => controller.toggleRoomPaused(room),
      onToggleAudio: () => controller.toggleRoomAudio(room),
      refreshDisabled: controller.isRefreshingAll.value,
      isMain: index == 0 && controller.isMainSubLayoutActive,
      loadDanmaku: loadDanmaku,
    );
    return MultiRoomTileGestureSurface(
      // 单击画面同时切换页面 TopBar 与本格按钮。单击、双击放在同一个
      // recognizer 上，确保双击聚焦不会额外触发两套控件显隐。
      onTogglePageOverlay: controller.toggleOverlay,
      onToggleTileControls: playerController.toggleTileControls,
      onDoubleTap: () => controller.focusRoom(room.key),
      child: AnimatedSwitcher(
        key: ValueKey(room.key),
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: DragTarget<int>(
          onWillAcceptWithDetails: (details) => details.data != index,
          onAcceptWithDetails: (details) {
            controller.swapRooms(details.data, index);
          },
          builder: (ctx, candidates, rejected) {
            return Opacity(
              opacity: candidates.isNotEmpty ? 0.8 : 1,
              child: LongPressDraggable<int>(
                data: index,
                delay: const Duration(milliseconds: 300),
                feedback: Opacity(
                  opacity: 0.85,
                  child: Material(
                    color: Colors.transparent,
                    child: SizedBox(
                      width: MediaQuery.of(ctx).size.width * 0.4,
                      child: _MultiRoomTile(
                        item: room,
                        controller: controller.playerFor(room),
                        onRemove: () => {},
                        isMain: index == 0 && controller.isMainSubLayoutActive,
                        loadDanmaku: loadDanmaku,
                      ),
                    ),
                  ),
                ),
                childWhenDragging: Opacity(
                  opacity: 0.4,
                  child: tile,
                ),
                child: tile,
              ),
            );
          },
        ),
      ),
    );
  }

  /// 选出让每格画面最大的列数。
  ///
  /// 画面按 16:9 等比缩放（不裁切），格子比例与之不符时会留黑边。因此逐个试列数，
  /// 算出该排法下画面实际能渲染多大，取最大者 —— 横屏放两个时它会自然选出
  /// 上下排（1 列），因为上下排每格更宽，画面比左右并排大约 50%。
  int _bestColumnCount(int length, double width, double height, double gap) {
    if (length <= 1 || width <= 0 || height <= 0) {
      return 1;
    }
    var bestColumns = 1;
    var bestArea = -1.0;
    for (var columns = 1; columns <= length; columns += 1) {
      final rows = (length / columns).ceil();
      final cellWidth = (width - gap * (columns - 1)) / columns;
      final cellHeight = (height - gap * (rows - 1)) / rows;
      if (cellWidth <= 0 || cellHeight <= 0) {
        continue;
      }
      // 画面按 contain 缩放后的实际尺寸。
      final videoWidth =
          cellWidth / cellHeight > 16 / 9 ? cellHeight * 16 / 9 : cellWidth;
      final videoHeight = videoWidth * 9 / 16;
      final area = videoWidth * videoHeight;
      if (area > bestArea) {
        bestArea = area;
        bestColumns = columns;
      }
    }
    return bestColumns;
  }

  Widget _buildChatPanelLayout(
    List<MultiRoomItem> rooms,
    BoxConstraints constraints,
    double gap, {
    required bool mainSubLayoutActive,
    required double chatPanelRatio,
  }) {
    final chatRoomIndex =
        controller.chatTargetIndex.value.clamp(0, rooms.length - 1);
    final chatController = controller.playerFor(rooms[chatRoomIndex]);

    if (rooms.length == 2) {
      return Padding(
        padding: EdgeInsets.all(gap),
        child: LayoutBuilder(
          builder: (ctx, innerConstraints) {
            final chatWidth = _chatPanelWidth(
              innerConstraints.maxWidth,
              gap,
              chatPanelRatio,
              minWidth: mainSubLayoutActive ? _multiRoomTileMinWidth : 0,
            );
            final dragHandle =
                _buildChatResizeHandle(innerConstraints.maxWidth, gap);
            // 主次布局：左主格 + 右（上次直播间小 + 下聊天区大）。
            if (mainSubLayoutActive) {
              return Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _tileAt(0, rooms, loadDanmaku: true),
                  ),
                  SizedBox(width: gap),
                  dragHandle,
                  SizedBox(width: gap),
                  SizedBox(
                    width: chatWidth,
                    child: Column(
                      children: [
                        Expanded(
                          flex: 2,
                          child: _tileAt(1, rooms, loadDanmaku: false),
                        ),
                        SizedBox(height: gap),
                        Expanded(
                          flex: 3,
                          child: _ChatPanel(
                            rooms: rooms,
                            chatController: chatController,
                            chatRoomIndex: chatRoomIndex,
                            onSelect: (i) =>
                                controller.chatTargetIndex.value = i,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: _tileAt(0, rooms)),
                      SizedBox(height: gap),
                      Expanded(child: _tileAt(1, rooms)),
                    ],
                  ),
                ),
                SizedBox(width: gap),
                dragHandle,
                SizedBox(width: gap),
                SizedBox(
                  width: chatWidth,
                  child: _ChatPanel(
                    rooms: rooms,
                    chatController: chatController,
                    chatRoomIndex: chatRoomIndex,
                    onSelect: (i) => controller.chatTargetIndex.value = i,
                  ),
                ),
              ],
            );
          },
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.all(gap),
      child: LayoutBuilder(
        builder: (ctx, innerConstraints) {
          final chatColumnWidth = _chatPanelWidth(
            innerConstraints.maxWidth,
            gap,
            chatPanelRatio,
            minWidth: mainSubLayoutActive
                ? _multiRoomTileMinWidth * 2 + gap
                : _multiRoomTileMinWidth,
          );
          final dragHandle =
              _buildChatResizeHandle(innerConstraints.maxWidth, gap);
          return Row(
            children: [
              Expanded(
                child: mainSubLayoutActive
                    ? _tileAt(0, rooms, loadDanmaku: true)
                    : Column(
                        children: [
                          Expanded(child: _tileAt(0, rooms)),
                          SizedBox(height: gap),
                          Expanded(child: _tileAt(2, rooms)),
                        ],
                      ),
              ),
              SizedBox(width: gap),
              dragHandle,
              SizedBox(width: gap),
              SizedBox(
                width: chatColumnWidth,
                child: Column(
                  children: [
                    Expanded(
                      flex: mainSubLayoutActive ? 2 : 1,
                      child: mainSubLayoutActive
                          ? Row(
                              children: [
                                Expanded(
                                  child: _tileAt(
                                    1,
                                    rooms,
                                    loadDanmaku: false,
                                  ),
                                ),
                                SizedBox(width: gap),
                                Expanded(
                                  child: _tileAt(
                                    2,
                                    rooms,
                                    loadDanmaku: false,
                                  ),
                                ),
                              ],
                            )
                          : _tileAt(1, rooms),
                    ),
                    SizedBox(height: gap),
                    Expanded(
                      flex: mainSubLayoutActive ? 3 : 1,
                      child: _ChatPanel(
                        rooms: rooms,
                        chatController: chatController,
                        chatRoomIndex: chatRoomIndex,
                        onSelect: (i) => controller.chatTargetIndex.value = i,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static const double _chatResizeHandleWidth = 24;
  // The native action row needs room for the five primary actions plus the
  // quality/line controls before it has to collapse them into an overflow menu.
  static const double _multiRoomTileMinWidth = 352;

  double _mainSubSideWidth(double contentWidth) {
    if (contentWidth <= 0) return 0;
    final proportional = contentWidth * 2 / 5;
    if (proportional >= _multiRoomTileMinWidth) return proportional;
    return contentWidth < _multiRoomTileMinWidth
        ? contentWidth
        : _multiRoomTileMinWidth;
  }

  double _chatPanelWidth(
    double availableWidth,
    double gap,
    double chatPanelRatio, {
    double minWidth = 0,
  }) {
    final contentWidth = availableWidth - _chatResizeHandleWidth - gap * 2;
    final resizableWidth = contentWidth > 0 ? contentWidth : 0.0;
    if (resizableWidth == 0) return 0;
    final lowerBound = minWidth.clamp(0.0, resizableWidth).toDouble();
    final upperBound =
        (resizableWidth * 0.6).clamp(lowerBound, resizableWidth).toDouble();
    return (resizableWidth * chatPanelRatio)
        .clamp(lowerBound, upperBound)
        .toDouble();
  }

  Widget _buildChatResizeHandle(double availableWidth, double gap) {
    final contentWidth = availableWidth - _chatResizeHandleWidth - gap * 2;
    final resizableWidth = contentWidth > 0 ? contentWidth : 1.0;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) {
          // 聊天区位于手柄右侧：手柄右移时宽度应减小。
          controller.changeChatPanelRatio(
            controller.chatPanelRatio.value - details.delta.dx / resizableWidth,
          );
        },
        child: Container(
          width: _chatResizeHandleWidth,
          color: Colors.transparent,
          alignment: Alignment.center,
          child: Container(
            width: 3,
            height: 64,
            decoration: const BoxDecoration(
              color: Colors.white38,
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ),
        ),
      ),
    );
  }

  void _showAddRoomSheet(BuildContext context) {
    final tabIndex = 0.obs;
    final alreadyInRoom = <String>{for (final r in controller.rooms) r.key};

    // 延后到当前指针事件结束后再打开，避免打开按钮的
    // 残留手势命中新弹层，同时保留点击遮罩和下滑关闭。
    _showStableBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(12),
          topRight: Radius.circular(12),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: AppStyle.bottomSheetPadding(),
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.only(left: 12),
                title: const Text("加入直播间"),
                trailing: _sheetCloseButton(sheetContext),
              ),
              Expanded(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Obx(() => IosSegments(
                            items: const [
                              IosSegment('follow', '关注(直播中)', symbol: 'heart'),
                              IosSegment('history', '历史', symbol: 'clock'),
                            ],
                            selectedIndex: tabIndex.value,
                            onSelected: (index) => tabIndex.value = index,
                            fallback: Row(
                              children: [
                                _TabChip("关注(直播中)", tabIndex.value == 0,
                                    () => tabIndex.value = 0),
                                const SizedBox(width: 8),
                                _TabChip("历史", tabIndex.value == 1,
                                    () => tabIndex.value = 1),
                              ],
                            ),
                          )),
                    ),
                    Expanded(
                      child: Obx(() {
                        if (tabIndex.value == 1) {
                          return _buildHistoryTab(alreadyInRoom);
                        }
                        return _buildFollowTab(alreadyInRoom);
                      }),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFollowTab(Set<String> alreadyInRoom) {
    final liveList = FollowService.instance.liveList;
    if (liveList.isEmpty) {
      return const Center(
          child: Text("没有直播中的关注", style: TextStyle(color: Colors.white70)));
    }
    return ListView.builder(
      itemCount: liveList.length,
      itemBuilder: (_, i) {
        final item = liveList[i];
        final added =
            alreadyInRoom.contains(MultiRoomItem.fromFollow(item).key);
        return FollowUserItem(
          item: item,
          playing: added,
          onTap: () {
            if (!added) {
              Get.back();
              controller.addRoomFromFollow(item);
            }
          },
        );
      },
    );
  }

  Widget _buildHistoryTab(Set<String> alreadyInRoom) {
    final histories = DBService.instance.getHistores();
    if (histories.isEmpty) {
      return const Center(
          child: Text("没有历史记录", style: TextStyle(color: Colors.white70)));
    }
    return ListView.builder(
      itemCount: histories.length,
      itemBuilder: (_, i) {
        final item = histories[i];
        final site = Sites.allSites[item.siteId];
        final added = alreadyInRoom.contains("${item.siteId}_${item.roomId}");
        return ListTile(
          leading: site != null
              ? Image.asset(site.logo, width: 32, height: 32)
              : const Icon(Icons.live_tv, color: Colors.white54),
          title: Text(item.userName,
              style: TextStyle(color: added ? Colors.white38 : Colors.white)),
          subtitle: Text(site?.name ?? item.siteId,
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
          enabled: !added,
          onTap: () {
            if (!added) {
              Get.back();
              controller.addRoomFromHistory(item);
            }
          },
        );
      },
    );
  }
}

class _ChatPanel extends StatefulWidget {
  final List<MultiRoomItem> rooms;
  final MultiRoomPlayerController chatController;
  final int chatRoomIndex;
  final void Function(int) onSelect;

  const _ChatPanel({
    required this.rooms,
    required this.chatController,
    required this.chatRoomIndex,
    required this.onSelect,
  });

  @override
  State<_ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<_ChatPanel> {
  final ScrollController _scrollController = ScrollController();

  /// 用户是否停留在列表底部附近；为 false 时新弹幕到达不再强制拉回底部。
  bool _followBottom = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final nearBottom = pos.pixels >= pos.maxScrollExtent - 50;
    if (_followBottom != nearBottom) {
      _followBottom = nearBottom;
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rooms = widget.rooms;
    final chatController = widget.chatController;
    final chatRoomIndex = widget.chatRoomIndex;
    final onSelect = widget.onSelect;
    final parentTheme = Theme.of(context);
    final darkTheme = parentTheme.copyWith(
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: parentTheme.colorScheme.primary,
        brightness: Brightness.dark,
      ),
    );
    return Theme(
      data: darkTheme,
      child: GlassSurface(
        role: GlassSurfaceRole.platformViewControl,
        radius: 8,
        disablePlatformViewBackdrop: true,
        fallbackColor: const Color(0xff101114),
        child: ColoredBox(
          color: const Color(0xcc101114),
          child: Column(
            children: [
          IosSegments(
            dark: true,
            eager: true,
            padding: const EdgeInsets.all(6),
            items: [
              for (final room in rooms)
                IosSegment(room.key, room.userName, asset: room.site.logo),
            ],
            selectedIndex: chatRoomIndex,
            onSelected: onSelect,
            fallback: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black54, Colors.transparent],
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: List.generate(rooms.length, (i) {
                  final room = rooms[i];
                  final selected = i == chatRoomIndex;
                  return GestureDetector(
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: selected ? Colors.white30 : Colors.transparent,
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset(
                            room.site.logo,
                            width: 20,
                            height: 20,
                            opacity: selected
                                ? const AlwaysStoppedAnimation(1)
                                : const AlwaysStoppedAnimation(0.5),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            room.userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? Colors.white : Colors.white54,
                              fontSize: 13,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          Obx(() {
            final count = chatController.viewerCount.value;
            if (count == null || !chatController.liveStatus.value) {
              return const SizedBox.shrink();
            }
            return Text(
              '当前在线 $count',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            );
          }),
          // 竖向弹幕列表
          Expanded(
            child: Obx(() {
              final msgs = chatController.chatMessages;
              if (msgs.isEmpty) {
                return const Center(
                  child: Text("暂无弹幕",
                      style: TextStyle(color: Colors.white24, fontSize: 12)),
                );
              }
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_scrollController.hasClients && _followBottom) {
                  _scrollController.jumpTo(
                    _scrollController.position.maxScrollExtent,
                  );
                }
              });
              return ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                itemCount: msgs.length,
                itemBuilder: (_, i) {
                  final msg = msgs[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: ChatMessageItem(message: msg),
                  );
                },
              );
            }),
          ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _TabChip(this.label, this.selected, this.onTap);
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? Colors.white24 : Colors.white10,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label,
            style: TextStyle(
              color: selected ? Colors.white : Colors.white54,
              fontSize: 14,
            )),
      ),
    );
  }
}

class _MultiRoomTile extends StatefulWidget {
  final MultiRoomItem item;
  final MultiRoomPlayerController controller;
  final VoidCallback onRemove;
  final VoidCallback? onSetMain;
  final VoidCallback? onTogglePaused;
  final VoidCallback? onToggleAudio;
  final bool isMain;
  final bool refreshDisabled;

  /// 是否渲染画面弹幕层（1+3 主次布局的小格传 false）。
  final bool loadDanmaku;

  const _MultiRoomTile({
    super.key,
    required this.item,
    required this.controller,
    required this.onRemove,
    this.onSetMain,
    this.onTogglePaused,
    this.onToggleAudio,
    this.isMain = false,
    this.refreshDisabled = false,
    this.loadDanmaku = true,
  });

  @override
  State<_MultiRoomTile> createState() => _MultiRoomTileState();
}

class _MultiRoomTileState extends State<_MultiRoomTile> {
  bool _showVolumeSlider = false;
  bool _nativeVolumeVisible = false;

  void _setVolumeSliderVisible(bool visible) {
    if (_showVolumeSlider == visible) return;
    setState(() => _showVolumeSlider = visible);
    if (visible) {
      widget.controller.pauseTileControlsAutoHide();
    } else {
      widget.controller.resumeTileControlsAutoHide();
    }
  }

  @override
  void didUpdateWidget(covariant _MultiRoomTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller && _nativeVolumeVisible) {
      NativePlayerVolume.dismiss(owner: oldWidget.controller);
    }
    if (!_showVolumeSlider || oldWidget.controller == widget.controller) {
      return;
    }
    oldWidget.controller.resumeTileControlsAutoHide();
    widget.controller.pauseTileControlsAutoHide();
  }

  @override
  void dispose() {
    if (_nativeVolumeVisible) {
      NativePlayerVolume.dismiss(owner: widget.controller);
    }
    if (_showVolumeSlider) {
      widget.controller.resumeTileControlsAutoHide();
    }
    super.dispose();
  }

  void _toggleVolume() {
    final controller = widget.controller;
    if (controller.muted.value) {
      (widget.onToggleAudio ?? controller.toggleMute).call();
    } else {
      _setVolumeSliderVisible(!_showVolumeSlider);
    }
  }

  Future<void> _showNativeVolume(Rect anchor) async {
    final controller = widget.controller;
    controller.pauseTileControlsAutoHide();
    _nativeVolumeVisible = true;
    final shown = await NativePlayerVolume.show(
      owner: controller,
      anchor: anchor,
      value: controller.volume.value,
      onChanged: (value) {
        if (mounted && widget.controller == controller) {
          controller.setVolume(value);
        }
      },
      onMute: () {
        if (mounted && widget.controller == controller) {
          (widget.onToggleAudio ?? controller.toggleMute).call();
        }
      },
      onDismissed: () {
        _nativeVolumeVisible = false;
        controller.resumeTileControlsAutoHide();
      },
    );
    if (!shown) {
      _nativeVolumeVisible = false;
      controller.resumeTileControlsAutoHide();
      if (mounted && widget.controller == controller) _toggleVolume();
    } else if (!mounted || widget.controller != controller) {
      await NativePlayerVolume.dismiss(owner: controller);
    }
  }

  Widget _buildTileBar(BuildContext context) {
    final controller = widget.controller;
    final visible = controller.showTileControls.value;
    final item = widget.item;
    final name = '${item.site.name} · ${item.userName}';
    final quality = controller.qualityInfo.value;
    final line = controller.lineInfo.value;
    final danmaku = controller.showDanmaku.value;
    final paused = controller.paused.value;
    final muted = controller.muted.value;
    final togglePaused = widget.onTogglePaused ?? controller.togglePaused;
    final refresh = widget.refreshDisabled ? null : controller.refreshRoom;
    void chooseQuality() => _showTileQualitySheet(context, controller);
    void chooseLine() => _showTileLineSheet(context, controller);

    // Keep the room name and stream options accessible when the timed
    // controls disappear. A single native row owns all bottom actions.
    final fallback = Stack(
      alignment: Alignment.bottomLeft,
      children: [
        Padding(
          padding: const EdgeInsets.all(2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
              if (quality.isNotEmpty)
                Flexible(child: _InfoChip(text: quality, onTap: chooseQuality)),
              if (line.isNotEmpty)
                Flexible(child: _InfoChip(text: line, onTap: chooseLine)),
            ],
          ),
        ),
        AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: visible ? 1 : 0,
          child: IgnorePointer(
            ignoring: !visible,
            child: Align(
              alignment: Alignment.bottomRight,
              child: MultiRoomTileActionBar(
                children: [
                  _OverlayButton(
                    tooltip: danmaku ? '关闭弹幕' : '开启弹幕',
                    icon: danmaku ? Remix.message_3_line : Remix.message_3_fill,
                    onPressed: controller.toggleDanmaku,
                  ),
                  _OverlayButton(
                    tooltip: paused ? '继续播放' : '暂停播放',
                    icon: paused ? Icons.play_arrow : Icons.pause,
                    onPressed: togglePaused,
                  ),
                  _OverlayButton(
                    tooltip: '刷新',
                    icon: Remix.refresh_line,
                    onPressed: refresh,
                  ),
                  _OverlayButton(
                    tooltip: muted ? '取消静音' : '调节音量',
                    icon: muted ? Remix.volume_mute_line : Remix.volume_up_line,
                    onPressed: _toggleVolume,
                  ),
                  _OverlayButton(
                    tooltip: '移除',
                    icon: Remix.close_line,
                    onPressed: widget.onRemove,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    if (!visible && quality.isEmpty && line.isEmpty) return fallback;
    return IosActionBar(
      floating: true,
      dark: true,
      eager: true,
      height: 44,
      splitAt: 0,
      status: name,
      actions: [
        if (visible) ...[
          IosAction(
              danmaku ? '关闭弹幕' : '开启弹幕',
              danmaku ? 'text.bubble.fill' : 'text.bubble',
              controller.toggleDanmaku,
              selected: danmaku),
          IosAction(paused ? '继续播放' : '暂停播放',
              paused ? 'play.fill' : 'pause.fill', togglePaused),
          IosAction('刷新', 'arrow.clockwise', refresh),
          IosAction(
              muted ? '取消静音' : '调节音量',
              muted ? 'speaker.slash.fill' : 'speaker.wave.2.fill',
              muted ? _toggleVolume : null,
              onAnchor: muted ? null : _showNativeVolume),
        ],
        if (quality.isNotEmpty)
          IosAction(quality, 'tv', chooseQuality, showLabel: true),
        if (line.isNotEmpty)
          IosAction(line, 'network', chooseLine, showLabel: true),
        if (visible) IosAction('移除', 'xmark', widget.onRemove),
      ],
      fallback: fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ClipRRect(
      borderRadius: AppStyle.radius8,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black,
          border: Border.all(color: Colors.white24),
          borderRadius: AppStyle.radius8,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Obx(
                () => PlayerViewGate(
                  ready: controller.playerViewReady.value,
                  waitingBuilder: (_) => const SizedBox.expand(),
                  readyBuilder: (_) => Video(
                    key: ValueKey('multi-room-video-${controller.item.key}'),
                    controller: controller.videoController,
                    controls: NoVideoControls,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            // 弹幕铺在画面区域上。行数按格子高度自适应，格子太矮时会自动隐藏。
            if (widget.loadDanmaku)
              Positioned.fill(
                child: Obx(
                  () => controller.showDanmaku.value
                      ? _DanmakuLayer(
                          controller: controller,
                          maxVisible: AppSettingsController
                              .instance.danmuMaxVisible.value,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            Positioned.fill(
              child: Obx(
                () {
                  if (controller.loading.value) {
                    return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    );
                  }
                  if (controller.errorText.value.isNotEmpty) {
                    return _CenterText(controller.errorText.value);
                  }
                  if (!controller.liveStatus.value) {
                    return _CenterText(
                        controller.statusUnconfirmed ? "暂无法确认开播状态" : "未开播");
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
            Positioned(
              left: 6,
              top: 6,
              // 状态徽标：断流重试 / 弹幕重连
              child: Obx(() {
                final status = controller.streamStatus.value;
                final failure = controller.danmakuError.value;
                if (status.isEmpty && failure.isNotEmpty) {
                  return Tooltip(
                    message: failure,
                    child: IosGlassButton(
                      floating: true,
                      dark: true,
                      eager: true,
                      width: 116,
                      action: IosAction('重连弹幕', 'arrow.clockwise',
                          controller.reconnectDanmaku,
                          showLabel: true),
                      fallback: TextButton.icon(
                        style: TextButton.styleFrom(
                          backgroundColor: Colors.black87,
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: controller.reconnectDanmaku,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('重连弹幕'),
                      ),
                    ),
                  );
                }
                if (status.isEmpty) {
                  return const SizedBox.shrink();
                }
                final isStream = status.contains("重试中");
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isStream
                        ? Colors.red.withAlpha(200)
                        : Colors.amber.withAlpha(200),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                );
              }),
            ),
            if (widget.onSetMain != null)
              Positioned(
                right: 4,
                top: 4,
                child: IosGlassButton(
                  floating: true,
                  dark: true,
                  eager: true,
                  action: IosAction(
                    widget.isMain ? "当前主画面" : "设为主画面",
                    widget.isMain ? 'pin.fill' : 'pin',
                    widget.isMain ? null : widget.onSetMain,
                    selected: widget.isMain,
                  ),
                  fallback: _OverlayButton(
                    tooltip: widget.isMain ? "当前主画面" : "设为主画面",
                    icon: widget.isMain
                        ? Icons.push_pin
                        : Icons.push_pin_outlined,
                    onPressed: widget.isMain ? null : widget.onSetMain,
                    color: widget.isMain ? Colors.amber : Colors.white,
                  ),
                ),
              ),
            Positioned(
              left: 4,
              right: 4,
              bottom: 4,
              child: Obx(() => _buildTileBar(context)),
            ),
            // 音量滑条
            Positioned(
              right: 4,
              bottom: 48,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: _showVolumeSlider ? 1 : 0,
                child: IgnorePointer(
                  ignoring: !_showVolumeSlider,
                  child: Obx(
                    () => ImmersiveVolumeSlider(
                      inlineVisible: _showVolumeSlider,
                      value: controller.volume.value,
                      muteTooltip: "静音此直播间",
                      onChanged: controller.setVolume,
                      onMute: () {
                        (widget.onToggleAudio ?? controller.toggleMute).call();
                        _setVolumeSliderVisible(false);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单格的弹幕渲染层。
///
/// 画面按 16:9 `contain` 缩放后不一定铺满格子，这里把弹幕限制在画面实际区域内，
/// 免得弹幕跑到黑边上。行数交给 `AppSettingsController` 按视口高度自适应：
/// 格子矮时行数会被 clamp 变少，太矮时直接隐藏。
class _DanmakuLayer extends StatelessWidget {
  final MultiRoomPlayerController controller;

  final int maxVisible;
  const _DanmakuLayer({required this.controller, required this.maxVisible});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = constraints.maxWidth;
        final tileHeight = constraints.maxHeight;
        if (tileWidth <= 0 || tileHeight <= 0) {
          return const SizedBox.shrink();
        }
        // 与 Video 的 BoxFit.contain 保持一致，算出画面实际占据的矩形。
        final videoWidth =
            tileWidth / tileHeight > 16 / 9 ? tileHeight * 16 / 9 : tileWidth;
        final videoHeight = videoWidth * 9 / 16;
        final settings = AppSettingsController.instance;
        final resolvedLineCount = settings.resolveDanmuTargetLineCount(
          viewportHeight: videoHeight,
          area: settings.danmuArea.value,
          fontSize: settings.danmuSize.value,
          lineCount: settings.danmuLineCount.value,
        );
        final hideDanmu = resolvedLineCount <= 0;
        return Center(
          child: SizedBox(
            width: videoWidth,
            height: videoHeight,
            child: IgnorePointer(
              child: DanmakuScreen(
                createdController: controller.initDanmakuController,
                option: DanmakuOption(
                  maxVisibleCount: maxVisible,
                  fontSize: settings.danmuSize.value,
                  fontFamily: Platform.isWindows ? "Microsoft YaHei" : null,
                  area: settings.resolveDanmuEffectiveArea(
                    viewportHeight: videoHeight,
                    area: settings.danmuArea.value,
                    fontSize: settings.danmuSize.value,
                    lineCount: settings.danmuLineCount.value,
                  ),
                  lineHeight: settings.resolveDanmuLineHeight(
                    viewportHeight: videoHeight,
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
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 每格底部可点击的信息胶囊（清晰度/线路）。
class _InfoChip extends StatelessWidget {
  final String text;
  final VoidCallback onTap;

  const _InfoChip({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.black.withAlpha(160),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 11),
        ),
      ),
    );
  }
}

Future<void> _showTileQualitySheet(
  BuildContext context,
  MultiRoomPlayerController controller,
) async {
  final qualities = controller.qualities;
  if (qualities.isEmpty) return;
  if (IosPanel.available) {
    final result = await IosPanel.show(
      title: '选择清晰度',
      tag: 'multiRoomPanel',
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
          'subtitle': '允许多开根据缓冲、内存和设备负载调整',
          'selected': !controller.qualityLocked.value
        },
        for (var i = 0; i < qualities.length; i++)
          {
            'id': '$i',
            'label': qualities[i].quality,
            'selected':
                controller.qualityLocked.value && i == controller.qualityIndex
          },
      ],
    );
    if (result.handled) {
      if (!context.mounted) return;
      final index = int.tryParse(result.action ?? '');
      if (index == -1) controller.useAutomaticQuality();
      if (index != null && index >= 0 && index < controller.qualities.length) {
        controller.changeQuality(index);
      }
      return;
    }
    if (!context.mounted) return;
  }
  _showStableBottomSheet(
    context: context,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text(
              "选择清晰度",
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            trailing: _sheetCloseButton(sheetContext),
          ),
          Obx(() {
            final currentDisplayQuality = controller.qualityInfo.value;
            final comparison = controller.qualityComparisonInfo;
            if (comparison == null || currentDisplayQuality.isEmpty) {
              return const SizedBox.shrink();
            }
            return ListTile(
              title: const Text("当前画质"),
              subtitle: Text(comparison),
            );
          }),
          Obx(
            () => ListTile(
              title: const Text("自动"),
              subtitle: const Text("允许多开根据缓冲、内存和设备负载调整"),
              trailing: controller.qualityLocked.value
                  ? null
                  : const Icon(Icons.check, size: 18),
              onTap: () {
                Navigator.of(sheetContext).pop();
                controller.useAutomaticQuality();
              },
            ),
          ),
          for (var i = 0; i < qualities.length; i++)
            ListTile(
              title: Text(qualities[i].quality),
              trailing: i == controller.qualityIndex
                  ? const Icon(Icons.check, size: 18)
                  : null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                controller.changeQuality(i);
              },
            ),
        ],
      ),
    ),
  );
}

Future<void> _showTileLineSheet(
  BuildContext context,
  MultiRoomPlayerController controller,
) async {
  final urls = controller.playUrls;
  if (urls.isEmpty) return;
  if (IosPanel.available) {
    final result = await IosPanel.show(
      title: '选择线路',
      tag: 'multiRoomPanel',
      items: [
        for (var i = 0; i < urls.length; i++)
          {
            'id': '$i',
            'label': '线路${i + 1}',
            'selected': i == controller.lineIndex
          },
      ],
    );
    if (result.handled) {
      if (!context.mounted) return;
      final index = int.tryParse(result.action ?? '');
      if (index != null && index >= 0 && index < controller.playUrls.length) {
        controller.changeLine(index);
      }
      return;
    }
    if (!context.mounted) return;
  }
  _showStableBottomSheet(
    context: context,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text(
              "选择线路",
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            trailing: _sheetCloseButton(sheetContext),
          ),
          for (var i = 0; i < urls.length; i++)
            ListTile(
              title: Text("线路${i + 1}"),
              trailing: i == controller.lineIndex
                  ? const Icon(Icons.check, size: 18)
                  : null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                controller.changeLine(i);
              },
            ),
        ],
      ),
    ),
  );
}

Widget _sheetCloseButton(BuildContext context) {
  void close() => Navigator.of(context).pop();
  return IosGlassButton(
    action: IosAction('关闭', 'xmark', close),
    fallback: IconButton(
      tooltip: '关闭',
      onPressed: close,
      icon: const Icon(Remix.close_line),
    ),
  );
}

bool _stableBottomSheetActive = false;

void _showStableBottomSheet({
  required BuildContext context,
  required WidgetBuilder builder,
  ShapeBorder? shape,
}) {
  if (_stableBottomSheetActive) return;
  _stableBottomSheetActive = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) {
      _stableBottomSheetActive = false;
      return;
    }
    try {
      Utils.showModalBottomSheetSafe(
        context: context,
        shape: shape,
        builder: builder,
      ).whenComplete(() => _stableBottomSheetActive = false);
    } catch (_) {
      _stableBottomSheetActive = false;
      rethrow;
    }
  });
  WidgetsBinding.instance.scheduleFrame();
}

class MultiRoomTileActionBar extends StatelessWidget {
  const MultiRoomTileActionBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      onDoubleTap: () {},
      child: GlassSurface(
        role: GlassSurfaceRole.platformViewControl,
        radius: 18,
        // 窄格子里保留按钮的点击区域，允许横滑查看其余操作。
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _OverlayButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;

  const _OverlayButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color = Colors.white,
  });
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: IconButton(
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        style: IconButton.styleFrom(
          backgroundColor: Colors.black.withAlpha(150),
          foregroundColor: color,
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
      ),
    );
  }
}

class _CenterText extends StatelessWidget {
  final String text;

  const _CenterText(this.text);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: AppStyle.edgeInsetsA8,
        color: Colors.black.withAlpha(150),
        child: Text(
          text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
      ),
    );
  }
}
