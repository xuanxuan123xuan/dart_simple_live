import 'dart:io';
import 'dart:math' as math;

import 'package:floating/floating.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/recordings/recording_menu_tile.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_contribution_rank_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_scroll_fade.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_tab_bar.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';
import 'package:simple_live_app/widgets/chat_message_item.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/player_view_gate.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';
import 'package:simple_live_app/widgets/status/app_empty_widget.dart';
import 'package:simple_live_app/widgets/superchat_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// Keep the original video mounted for AVKit without painting the texture,
/// danmaku or controls in the room, or accepting gestures on them.
class IosPipPlayerSurface extends StatelessWidget {
  const IosPipPlayerSurface({
    required this.hidden,
    required this.loading,
    required this.child,
    super.key,
  });

  final bool hidden;
  final bool loading;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          Visibility(
            visible: !hidden,
            maintainState: true,
            child: child,
          ),
          if (hidden && loading)
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  SizedBox(height: 12),
                  Text(
                    '小窗加载中',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class LiveRoomPage extends GetView<LiveRoomController> {
  static const double _desktopSidePanelWidth = 300.0;
  static const double _desktopSidePanelCollapsedWidth = 48.0;
  static const double _actionSpacing = 8;

  const LiveRoomPage({Key? key}) : super(key: key);

  double _bottomSafeInset(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final viewPadding = mediaQuery.viewPadding.bottom;
    final padding = mediaQuery.padding.bottom;
    return viewPadding > padding ? viewPadding : padding;
  }

  double _bottomActionInset(BuildContext context) {
    if (Platform.isIOS &&
        MediaQuery.of(context).orientation == Orientation.landscape) {
      return 0;
    }
    final safeInset = _bottomSafeInset(context);
    if (!Platform.isIOS) {
      return safeInset;
    }
    return safeInset.clamp(0.0, 16.0).toDouble();
  }

  Rect? _sharePositionOrigin(BuildContext context) {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return null;
    }
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  bool get _isDesktop {
    return Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  }

  double _landscapeSideWidth(double maxWidth) {
    if (maxWidth <= _desktopSidePanelWidth) {
      return 0.0;
    }
    if (_isDesktop && controller.desktopSidePanelCollapsed.value) {
      return _desktopSidePanelCollapsedWidth;
    }
    return _desktopSidePanelWidth;
  }

  Widget _buildRoomTitleText() {
    return Obx(
      () => Text(
        controller.detail.value?.title ?? "直播间",
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildGlassAppBarButton({
    required BuildContext context,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: _buildStaticGlassPanel(
        context,
        radius: 22,
        child: IconButton(
          onPressed: onPressed,
          icon: Icon(icon),
        ),
      ),
    );
  }

  Widget _buildMobileAppBarTitle(BuildContext context) {
    return SizedBox(
      height: kToolbarHeight,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: kToolbarHeight),
              child: Center(
                child: _buildRoomTitleText(),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(
                left: math.max(MediaQuery.paddingOf(context).left, 8),
              ),
              child: _buildGlassAppBarButton(
                context: context,
                tooltip: "返回",
                onPressed: () => _handleBack(context),
                icon: Icons.arrow_back,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: EdgeInsets.only(
                right: math.max(MediaQuery.paddingOf(context).right, 8),
              ),
              child: _buildGlassAppBarButton(
                context: context,
                tooltip: "更多",
                onPressed: showMore,
                icon: Icons.more_horiz,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandscapeAppBarTitle(BuildContext context) {
    if (_isDesktop) {
      return Obx(() => _buildLandscapeAppBarTitleContent(context));
    }
    return _buildLandscapeAppBarTitleContent(context);
  }

  Widget _buildLandscapeAppBarTitleContent(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final sidePanelWidth = _landscapeSideWidth(constraints.maxWidth);
        final playerWidth = constraints.maxWidth - sidePanelWidth;
        return SizedBox(
          height: kToolbarHeight,
          child: Row(
            children: [
              SizedBox(
                width: playerWidth,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          left: kToolbarHeight,
                          right: 16,
                        ),
                        child: Center(
                          child: _buildRoomTitleText(),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: math.max(MediaQuery.paddingOf(context).left, 8),
                        ),
                        child: _buildGlassAppBarButton(
                          context: context,
                          tooltip: "返回",
                          onPressed: () => _handleBack(context),
                          icon: Icons.arrow_back,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: sidePanelWidth,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: math.max(MediaQuery.paddingOf(context).right, 8),
                    ),
                    child: _buildGlassAppBarButton(
                      context: context,
                      tooltip: "更多",
                      onPressed: showMore,
                      icon: Icons.more_horiz,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDesktopOverlayIconButton({
    required BuildContext context,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: _buildStaticGlassPanel(
        context,
        radius: 24,
        role: GlassSurfaceRole.platformViewControl,
        child: IconButton(
          onPressed: onPressed,
          icon: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildDesktopOverlayButtons(
    BuildContext context, {
    required bool hasLandscapeActionPanel,
  }) {
    return Obx(() {
      final collapsed = controller.desktopSidePanelCollapsed.value;
      final showControls = controller.showControlsState.value;
      return Stack(
        children: [
          if (!hasLandscapeActionPanel || collapsed)
            Positioned(
              right: 12,
              top: collapsed ? 56 : 12,
              child: _buildDesktopOverlayIconButton(
                context: context,
                tooltip: "更多",
                icon: Icons.more_horiz,
                onPressed: showMore,
              ),
            ),
          if (showControls)
            Positioned(
              left: 12,
              top: 12,
              child: _buildDesktopOverlayIconButton(
                context: context,
                tooltip: "返回",
                icon: Icons.arrow_back,
                onPressed: () => _handleBack(context),
              ),
            ),
          if (showControls && Platform.isWindows && collapsed)
            Positioned(
              right: 12,
              top: 12,
              child: _buildDesktopOverlayIconButton(
                context: context,
                tooltip: "关闭",
                icon: Icons.close,
                onPressed: () => _handleBack(context),
              ),
            ),
          if (showControls && collapsed)
            Positioned(
              right: 12,
              top: 0,
              bottom: 0,
              child: Center(
                child: _buildDesktopOverlayIconButton(
                  context: context,
                  tooltip: "展开聊天区",
                  icon: Icons.chevron_left,
                  onPressed: controller.toggleDesktopSidePanel,
                ),
              ),
            ),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final page = Obx(() {
      if (Platform.isAndroid && controller.androidInPipState.value) {
        return _buildPipOnlyPage();
      }
      if (controller.loadError.value) {
        return Scaffold(
          appBar: const PageBar("直播间加载失败"),
          body: Padding(
            padding: AppStyle.edgeInsetsA12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                LottieBuilder.asset(
                  'assets/lotties/error.json',
                  height: 140,
                  repeat: false,
                ),
                const Text(
                  "直播间加载失败",
                  textAlign: TextAlign.center,
                ),
                AppStyle.vGap4,
                Text(
                  controller.error?.toString() ?? "未知错误",
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (controller.kuaishouRecoveryHint.isNotEmpty) ...[
                  AppStyle.vGap4,
                  Text(
                    controller.kuaishouRecoveryHint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                AppStyle.vGap4,
                Text(
                  "${controller.rxSite.value.id} - ${controller.rxRoomId.value}",
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: _actionSpacing,
                  runSpacing: _actionSpacing,
                  children: [
                    _errorAction(
                      label: '复制信息',
                      symbol: 'doc.on.doc',
                      icon: Remix.file_copy_line,
                      onPressed: controller.copyErrorDetail,
                    ),
                    _errorAction(
                      label: controller.kuaishouRefreshBlocked
                          ? "冷却中 ${formatKuaishouRecoveryCountdown(controller.kuaishouRecoveryRemainingSeconds.value)}"
                          : "刷新",
                      symbol: 'arrow.clockwise',
                      icon: Remix.refresh_line,
                      onPressed: controller.kuaishouRefreshBlocked
                          ? null
                          : controller.refreshRoom,
                    ),
                    if (controller.showKuaishouDeviceRecovery)
                      _errorAction(
                        label: controller.kuaishouDeviceRecoveryArmed.value
                            ? '等待自动重试'
                            : '重建设备会话',
                        symbol: 'arrow.triangle.2.circlepath',
                        icon: Remix.restart_line,
                        onPressed: controller
                                    .kuaishouDeviceRecoveryAvailable.value &&
                                !controller.kuaishouDeviceRecoveryArmed.value
                            ? controller.rebuildKuaishouDeviceSession
                            : null,
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      }
      if (controller.fullScreenState.value) {
        final duoLayout = IphoneDuoPostureService.instance.layout.value;
        return Scaffold(
          body: Platform.isIOS && duoLayout.isBookMode
              ? buildBookModeUI(context, duoLayout, fullscreen: true)
              : buildMediaPlayer(),
        );
      }
      return buildPageUI();
    });
    // Keep the exit policy in place through errors and changes of video layout.
    return Obx(() {
      final inWindow =
          controller.fullScreenState.value || controller.smallWindowState.value;
      return PopScope(
        canPop: Platform.isIOS && !inWindow,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) {
            if (Platform.isIOS) await controller.cancelAutoPipOnLeave();
          } else if (IosNativeTabs.unobstructed &&
              (inWindow || !Platform.isIOS)) {
            await _handleBack(context);
          }
        },
        child: page,
      );
    });
  }

  Widget _errorAction({
    required String label,
    required String symbol,
    required IconData icon,
    required VoidCallback? onPressed,
  }) =>
      IosGlassButton(
        width: label.length <= 4 ? 120 : 168,
        action: IosAction(label, symbol, onPressed, showLabel: true),
        fallback: TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        ),
      );

  /// Android PiP captures the whole Activity. Keep the Activity content
  /// limited to the video surface while the system window is active.
  Widget _buildPipOnlyPage() {
    return ColoredBox(
      color: Colors.black,
      child: _buildMediaPlayerContent(),
    );
  }

  Widget buildPageUI() {
    return Obx(() {
      final duoLayout = IphoneDuoPostureService.instance.layout.value;
      return OrientationBuilder(
        builder: (context, orientation) {
          final shortestSide = MediaQuery.sizeOf(context).shortestSide;
          final isCompactMobile = shortestSide < 600;
          final usePortraitLayout = PlatformUtils.isMobileApp &&
              isCompactMobile &&
              !controller.fullScreenState.value &&
              !controller.smallWindowState.value;
          final useBookLayout = Platform.isIOS &&
              duoLayout.isBookMode &&
              !controller.fullScreenState.value &&
              !controller.smallWindowState.value;
          final effectiveOrientation =
              usePortraitLayout ? Orientation.portrait : orientation;
          final hasLandscapeActionPanel =
              effectiveOrientation == Orientation.landscape;
          if (useBookLayout) {
            return Scaffold(
              body: buildBookModeUI(context, duoLayout),
            );
          }
          if (_isDesktop) {
            final body = effectiveOrientation == Orientation.portrait
                ? buildPhoneUI(context)
                : buildTabletUI(context);
            return Scaffold(
              body: MouseRegion(
                onEnter: (_) => controller.showControls(),
                onHover: (_) => controller.showControls(),
                child: Stack(
                  children: [
                    body,
                    _buildDesktopOverlayButtons(
                      context,
                      hasLandscapeActionPanel: hasLandscapeActionPanel,
                    ),
                  ],
                ),
              ),
            );
          }
          return Scaffold(
            appBar: AdaptiveBar(
                native:
                    _nativeRoomBar(context, landscape: hasLandscapeActionPanel),
                fallback: AppBar(
                  automaticallyImplyLeading: false,
                  titleSpacing: 0,
                  title: hasLandscapeActionPanel
                      ? _buildLandscapeAppBarTitle(context)
                      : _buildMobileAppBarTitle(context),
                )),
            body: effectiveOrientation == Orientation.portrait
                ? buildPhoneUI(context)
                : buildTabletUI(context),
          );
        },
      );
    });
  }

  Widget _nativeRoomBar(BuildContext context,
          {bool landscape = false, bool overlay = false}) =>
      Obx(() => NativeTopBar(
            title: controller.detail.value?.title ?? '直播间',
            overlay: overlay,
            sideWidth: landscape
                ? _landscapeSideWidth(MediaQuery.sizeOf(context).width)
                : 0,
            actions: [BarAction('更多', 'ellipsis', showMore)],
          ));

  Future<void> _handleBack(BuildContext context) async {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent || !IosNativeTabs.unobstructed) {
      return;
    }
    if (controller.smallWindowState.value || controller.fullScreenState.value) {
      await controller.exitPlayerWindowMode();
      return;
    }
    if (Platform.isIOS) {
      await Navigator.of(context).maybePop();
      return;
    }
    await controller.cancelAutoPipOnLeave();
    if (context.mounted &&
        route.isCurrent &&
        !Navigator.of(context).userGestureInProgress) {
      Navigator.of(context).pop();
    }
  }

  Widget buildPhoneUI(BuildContext context) {
    if (_isDesktop && controller.desktopSidePanelCollapsed.value) {
      return Column(
        children: [
          Expanded(
            child: buildMediaPlayer(),
          ),
          _buildCollapsedDesktopBottomPanel(context),
        ],
      );
    }
    return Obx(() {
      final glassOff =
          AppSettingsController.instance.glassMode.value == AppGlassMode.off;
      final profile = buildUserProfile(
        context,
        useStaticSurface: glassOff,
        showDividers: !glassOff,
      );
      return Column(
        children: [
          Obx(
            () => AspectRatio(
              aspectRatio: controller.douyinLayoutEnabled
                  ? (controller.douyinVideoAspectRatio ?? 16 / 9)
                  : 16 / 9,
              child: buildMediaPlayer(),
            ),
          ),
          if (glassOff) const SizedBox(height: 8),
          if (glassOff)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: profile,
            )
          else
            profile,
          buildMessageArea(),
          buildBottomActions(context),
        ],
      );
    });
  }

  Widget buildBookModeUI(
    BuildContext context,
    IphoneDuoLayoutState layout, {
    bool fullscreen = false,
  }) {
    final horizontal = layout.isHorizontalBookMode;
    double extent(Rect? rect, double fallback) =>
        (horizontal ? rect?.width : rect?.height) ?? fallback;

    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            horizontal ? constraints.maxWidth : constraints.maxHeight;
        final division = extent(layout.divisionFrame, 0);
        final fallback = math.max(0.0, (available - division) / 2);
        final primary = extent(layout.primaryPane, fallback);
        final secondary = extent(layout.secondaryPane, fallback);
        final total = primary + division + secondary;
        final scale = total > 0 ? available / total : 1.0;
        Widget pane(double length, Widget child) => SizedBox(
              width: horizontal ? length * scale : null,
              height: horizontal ? null : length * scale,
              child: child,
            );

        // Keep the same Flex and video element across a change of hinge axis.
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Flex(
            direction: horizontal ? Axis.horizontal : Axis.vertical,
            textDirection: TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pane(
                primary,
                fullscreen ? buildMediaPlayer() : _buildBookVideoPane(context),
              ),
              pane(division, const ColoredBox(color: Colors.black)),
              Expanded(
                child: fullscreen
                    ? _buildBookFullscreenContentPane(context, horizontal)
                    : _buildBookContentPane(context, horizontal),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBookVideoPane(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        buildMediaPlayer(),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AdaptiveBar(
            native: _nativeRoomBar(context, overlay: true),
            fallback: SafeArea(
              bottom: false,
              child: _buildMobileAppBarTitle(context),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBookContentPane(BuildContext context, bool horizontal) {
    final glassOff =
        AppSettingsController.instance.glassMode.value == AppGlassMode.off;
    return SafeArea(
      top: horizontal,
      bottom: true,
      child: Column(
        children: [
          buildUserProfile(
            context,
            useStaticSurface: glassOff,
            showDividers: !glassOff,
          ),
          buildMessageArea(),
          buildBottomActions(context),
        ],
      ),
    );
  }

  Widget _buildBookFullscreenContentPane(
      BuildContext context, bool horizontal) {
    return SafeArea(
      top: horizontal,
      bottom: true,
      child: Column(
        children: [
          buildMessageArea(),
          buildBottomActions(context),
        ],
      ),
    );
  }

  Widget buildTabletUI(BuildContext context) {
    return Obx(() {
      final collapsed =
          _isDesktop && controller.desktopSidePanelCollapsed.value;
      return Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: buildMediaPlayer(),
                ),
                if (!collapsed) _buildExpandedSidePanel(context),
              ],
            ),
          ),
          if (!collapsed)
            _roomActions(
              context,
              landscape: true,
              showPlayUrl:
                  AppSettingsController.instance.playerShowPlayUrl.value,
            ),
        ],
      );
    });
  }

  Widget _buildExpandedSidePanel(BuildContext context) {
    return SizedBox(
      width: _desktopSidePanelWidth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: _buildStaticGlassPanel(
          context,
          radius: 24,
          role: GlassSurfaceRole.content,
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              if (_isDesktop)
                Container(
                  padding: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.grey.withAlpha(25),
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Tooltip(
                        message: "折叠聊天区",
                        child: IconButton(
                          onPressed: controller.toggleDesktopSidePanel,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ),
                      _buildGlassAppBarButton(
                        context: context,
                        tooltip: "更多",
                        icon: Icons.more_horiz,
                        onPressed: showMore,
                      ),
                    ],
                  ),
                ),
              buildUserProfile(context, useStaticSurface: true),
              const SizedBox(height: 8),
              buildMessageArea(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsedDesktopBottomPanel(BuildContext context) {
    return _buildStaticGlassPanel(
      context,
      radius: 0,
      role: GlassSurfaceRole.navigation,
      child: Container(
        height: 48 + _bottomActionInset(context),
        padding: EdgeInsets.only(bottom: _bottomActionInset(context)),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Colors.grey.withAlpha(25),
            ),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 56,
              child: Tooltip(
                message: "展开聊天区",
                child: IconButton(
                  onPressed: controller.toggleDesktopSidePanel,
                  icon: const Icon(Icons.keyboard_arrow_up),
                ),
              ),
            ),
            const Expanded(
              child: Center(
                child: Icon(
                  Icons.chat_bubble_outline,
                  size: 18,
                  color: Colors.grey,
                ),
              ),
            ),
            const SizedBox(width: 56),
          ],
        ),
      ),
    );
  }

  Widget _buildGlassActionButton(
    BuildContext context, {
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return _buildStaticGlassPanel(
      context,
      radius: 18,
      role: Platform.isIOS ? GlassSurfaceRole.content : GlassSurfaceRole.control,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          textStyle: const TextStyle(fontSize: 14),
          padding: const EdgeInsets.all(6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
      ),
    );
  }

  Widget _buildStaticGlassPanel(
    BuildContext context, {
    required Widget child,
    required double radius,
    EdgeInsetsGeometry? padding,
    GlassSurfaceRole role = GlassSurfaceRole.control,
  }) {
    // Stay linked to the app's liquid-glass setting, but avoid the live video
    // backdrop path: the latter mirrors moving frames inside the glass and is
    // the source of both the odd refraction and extra raster work.
    return GlassSurface(
      role: role,
      radius: radius,
      padding: padding,
      liveBackdrop: false,
      disablePlatformViewBackdrop: true,
      child: child,
    );
  }

  Widget buildMediaPlayer() {
    final playerContent = _buildMediaPlayerContent();
    if (Platform.isIOS) {
      return Obx(() => IosPipPlayerSurface(
            hidden: controller.hideInlinePlayerForIosPip,
            loading: controller.iosPipStarting.value,
            child: playerContent,
          ));
    }
    if (!Platform.isAndroid) {
      return playerContent;
    }
    return PiPSwitcher(
      floating: controller.pip,
      childWhenDisabled: playerContent,
      childWhenEnabled: playerContent,
    );
  }

  Widget _buildMediaPlayerContent() {
    var boxFit = BoxFit.contain;
    double? aspectRatio;
    if (controller.douyinLayoutEnabled) {
      final scaleMode = AppSettingsController.instance.scaleMode.value;
      boxFit = scaleMode == 1
          ? BoxFit.fill
          : scaleMode == 2
              ? BoxFit.cover
              : BoxFit.contain;
      aspectRatio = scaleMode == 3
          ? 16 / 9
          : scaleMode == 4
              ? 4 / 3
              : null;
    } else if (AppSettingsController.instance.scaleMode.value == 0) {
      boxFit = BoxFit.contain;
    } else if (AppSettingsController.instance.scaleMode.value == 1) {
      boxFit = BoxFit.fill;
    } else if (AppSettingsController.instance.scaleMode.value == 2) {
      boxFit = BoxFit.cover;
    } else if (AppSettingsController.instance.scaleMode.value == 3) {
      boxFit = BoxFit.contain;
      aspectRatio = 16 / 9;
    } else if (AppSettingsController.instance.scaleMode.value == 4) {
      boxFit = BoxFit.contain;
      aspectRatio = 4 / 3;
    }
    return Stack(
      children: [
        const Positioned.fill(
          child: ColoredBox(color: Colors.black),
        ),
        Obx(
          () {
            final pauseUponEnteringBackgroundMode =
                !controller.backgroundPlaybackAllowed;
            return PlayerViewGate(
              ready: controller.playerViewReady.value,
              waitingBuilder: (_) => const SizedBox.expand(),
              readyBuilder: (_) => Video(
                key: controller.globalPlayerKey,
                controller: controller.videoController,
                pauseUponEnteringBackgroundMode:
                    pauseUponEnteringBackgroundMode,
                resumeUponEnteringForegroundMode:
                    pauseUponEnteringBackgroundMode,
                controls: (state) {
                  return playerControls(state, controller);
                },
                aspectRatio: aspectRatio,
                fit: boxFit,
                // 自己实现
                wakelock: false,
              ),
            );
          },
        ),
        Obx(
          () => Visibility(
            visible: controller.videoPresentationEnabled &&
                controller.showOfflineOverlay,
            child: const Center(
              child: Text(
                "未开播",
                style: TextStyle(fontSize: 16, color: Colors.white),
              ),
            ),
          ),
        ),
        Obx(
          () => Visibility(
            visible: controller.videoPresentationEnabled &&
                controller.waitingForPlaybackUrl.value &&
                !controller.showOfflineOverlay,
            child: const Center(
              child: Text(
                "正在获取播放地址",
                style: TextStyle(fontSize: 16, color: Colors.white),
              ),
            ),
          ),
        ),
        // 自动网络诊断提示（缓冲 2 次以上触发）
        Obx(
          () => controller.networkHint.value.isEmpty ||
                  !controller.videoPresentationEnabled
              ? const SizedBox.shrink()
              : Positioned(
                  left: 12,
                  top: 12,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 340),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(180),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      controller.networkHint.value,
                      style:
                          const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget buildUserProfile(
    BuildContext context, {
    bool useStaticSurface = false,
    bool showDividers = true,
  }) {
    const profileRadius = 16.0;
    final divider = BorderSide(color: Colors.grey.withAlpha(25));
    final content = Container(
      foregroundDecoration: showDividers
          ? BoxDecoration(
              border: useStaticSurface
                  ? Border.fromBorderSide(divider)
                  : Border.symmetric(horizontal: divider),
              borderRadius: useStaticSurface
                  ? BorderRadius.circular(profileRadius)
                  : null,
            )
          : null,
      padding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: showDividers ? 8 + divider.width : 8,
      ),
      child: Obx(
        () => Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.withAlpha(50)),
                borderRadius: AppStyle.radius24,
              ),
              child: NetImage(
                controller.detail.value?.userAvatar ?? "",
                width: 48,
                height: 48,
                borderRadius: 24,
              ),
            ),
            AppStyle.hGap12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    controller.detail.value?.userName ?? "",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  AppStyle.vGap4,
                  Row(
                    children: [
                      Image.asset(
                        controller.site.logo,
                        width: 20,
                      ),
                      AppStyle.hGap4,
                      Text(
                        controller.site.name,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            AppStyle.hGap12,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Remix.fire_fill,
                  size: 20,
                  color: Colors.orange,
                ),
                AppStyle.hGap4,
                Text(
                  Utils.onlineToString(
                    controller.online.value,
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (useStaticSurface) {
      return _buildStaticGlassPanel(
        context,
        radius: profileRadius,
        role: GlassSurfaceRole.content,
        child: content,
      );
    }
    if (Platform.isIOS) return content;
    return _buildStaticGlassPanel(context, radius: 0, child: content);
  }

  Widget buildBottomActions(BuildContext context) => _roomActions(context);

  Widget _roomActions(
    BuildContext context, {
    bool landscape = false,
    bool showPlayUrl = false,
  }) {
    return Obx(() {
      final followed = controller.followed.value;
      final followLabel = followed ? '取消关注' : '关注';
      final onFollow =
          followed ? controller.removeFollowUser : controller.followUser;
      final follow = _buildGlassActionButton(
        context,
        label: followLabel,
        icon: followed ? Remix.heart_fill : Remix.heart_line,
        onPressed: onFollow,
      );
      final refresh = _buildGlassActionButton(
        context,
        label: '刷新',
        icon: Remix.refresh_line,
        onPressed: controller.refreshRoom,
      );
      final share = Builder(
        builder: (buttonContext) => _buildGlassActionButton(
          context,
          label: '分享',
          icon: Remix.share_line,
          onPressed: () => controller.share(
            sharePositionOrigin: _sharePositionOrigin(buttonContext),
          ),
        ),
      );
      final row = Row(
        spacing: _actionSpacing,
        children: landscape
            ? [
                refresh,
                follow,
                const Spacer(),
                share,
                if (showPlayUrl)
                  _buildGlassActionButton(
                    context,
                    label: '复制播放直链',
                    icon: Remix.file_copy_line,
                    onPressed: controller.copyPlayUrl,
                  ),
              ]
            : [
                Expanded(child: follow),
                Expanded(child: refresh),
                Expanded(child: share),
              ],
      );

      final followAction = IosAction(
        followLabel,
        followed ? 'heart.fill' : 'heart',
        onFollow,
        selected: followed,
        showLabel: true,
      );
      final refreshAction = IosAction(
        '刷新',
        'arrow.clockwise',
        controller.refreshRoom,
        showLabel: true,
      );
      // Book-mode panes already consume the system insets in their SafeArea.
      final safe = MediaQuery.paddingOf(context);
      return IosActionBar(
        padding: EdgeInsets.fromLTRB(
          safe.left + 8,
          8,
          safe.right + 8,
          safe.bottom + 8,
        ),
        splitAt: landscape ? 2 : null,
        actions: [
          if (landscape) ...[
            refreshAction,
            followAction,
          ] else ...[
            followAction,
            refreshAction,
          ],
          IosAction(
            '分享',
            'square.and.arrow.up',
            null,
            showLabel: true,
            onAnchor: (rect) => controller.share(sharePositionOrigin: rect),
          ),
          if (showPlayUrl)
            IosAction(
              '复制播放直链',
              'doc.on.doc',
              controller.copyPlayUrl,
              showLabel: true,
            ),
        ],
        fallback: _flutterActionPanel(context, row, landscape),
      );
    });
  }

  Widget _flutterActionPanel(BuildContext context, Widget row, bool landscape) {
    if (landscape) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: _buildStaticGlassPanel(
          context,
          radius: 20,
          role: GlassSurfaceRole.content,
          padding: AppStyle.edgeInsetsV4.copyWith(
            bottom: _bottomActionInset(context) + 4,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: row,
          ),
        ),
      );
    }
    // Follow, refresh and share are inline actions below the chat.
    final glassOff = Platform.isIOS ||
        AppSettingsController.instance.glassMode.value == AppGlassMode.off;
    final content = Container(
      color: glassOff ? Theme.of(context).colorScheme.surface : null,
      decoration: glassOff
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: Colors.grey.withAlpha(25))),
            ),
      padding: AppStyle.edgeInsetsA8.copyWith(
        bottom: _bottomActionInset(context) + 8,
      ),
      child: row,
    );
    if (glassOff) return content;
    return _buildStaticGlassPanel(
      context,
      radius: 0,
      role: GlassSurfaceRole.navigation,
      child: content,
    );
  }

  Widget buildMessageArea() {
    return Obx(() {
      final hasSuperChatTab = controller.site.id == Constant.kBiliBili ||
          controller.site.id == Constant.kHuya;
      final pages = <Widget>[];
      final keys = <String>[];
      void addTab(String key) {
        switch (key) {
          case "chat":
            keys.add(key);
            pages.add(LiveRoomScrollFade(child: buildChatList()));
            break;
          case "super_chat":
            if (!hasSuperChatTab) return;
            keys.add(key);
            pages.add(LiveRoomScrollFade(child: buildSuperChats()));
            break;
          case "follow":
            keys.add(key);
            pages.add(buildFollowList());
            break;
          case "contribution_rank":
            if (!controller.supportsContributionRank ||
                !AppSettingsController.instance.contributionRankEnable.value) {
              return;
            }
            keys.add(key);
            pages.add(
              KeepAliveWrapper(
                child: LiveContributionRankPanel(controller: controller),
              ),
            );
            break;
          case "event_flow":
            if (!AppSettingsController.instance.liveEventFlowEnable.value) {
              return;
            }
            keys.add(key);
            pages.add(LiveRoomScrollFade(child: buildLiveEventFlow()));
            break;
          case "settings":
            keys.add(key);
            pages.add(LiveRoomScrollFade(child: buildSettings()));
            break;
        }
      }

      for (final key in AppSettingsController.instance.liveRoomTabSort) {
        addTab(key);
      }
      if (keys.isEmpty) {
        keys.add("chat");
        pages.add(LiveRoomScrollFade(child: buildChatList()));
      }
      String tabLabel(String key) {
        switch (key) {
          case "chat":
            return "聊天";
          case "super_chat":
            return controller.superChats.isNotEmpty
                ? "${controller.site.id == Constant.kHuya ? "头条" : "SC"}(${controller.superChats.length})"
                : controller.site.id == Constant.kHuya
                    ? "头条"
                    : "SC";
          case "follow":
            return "关注";
          case "contribution_rank":
            return controller.contributionRankTitle;
          case "event_flow":
            return controller.liveEventFlows.isNotEmpty
                ? "动态(${controller.liveEventFlows.length})"
                : "动态";
          case "settings":
            return "设置";
          default:
            return key;
        }
      }

      final selectedKey = controller.liveRoomSelectedPanelKey;
      final initialIndex =
          keys.contains(selectedKey) ? keys.indexOf(selectedKey) : 0;
      return Expanded(
        child: DefaultTabController(
          key: ValueKey(keys.join("|")),
          length: keys.length,
          initialIndex: initialIndex,
          child: Column(
            children: [
              Builder(
                builder: (context) {
                  final tabController = DefaultTabController.of(context);
                  LiveRoomTabBar buildBar() {
                    return LiveRoomTabBar(
                      controller: tabController,
                      labels: keys.map(tabLabel).toList(growable: false),
                      keys: keys,
                      onTabSelected: (index) => _selectLiveRoomTab(
                        tabController,
                        keys,
                        index,
                      ),
                      onTabChanged: (index) {
                        if (index >= 0 && index < keys.length) {
                          controller.liveRoomSelectedPanelKey = keys[index];
                        }
                      },
                      iconBuilder: _liveRoomTabIcon,
                    );
                  }

                  // Counter changes update only the labels, leaving the
                  // scrollable pages and their filters in place.
                  return keys.contains("super_chat") ||
                          keys.contains("event_flow")
                      ? Obx(buildBar)
                      : buildBar();
                },
              ),
              Expanded(
                child: TabBarView(
                  children: pages,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  void _selectLiveRoomTab(
    TabController tabController,
    List<String> keys,
    int index,
  ) {
    if (index < 0 || index >= keys.length) return;
    if (tabController.index != index) tabController.animateTo(index);
  }

  IconData _liveRoomTabIcon(String key, bool active) {
    return switch (key) {
      'chat' => active ? Icons.chat_bubble : Icons.chat_bubble_outline,
      'super_chat' => active ? Icons.star : Icons.star_border,
      'follow' => active ? Icons.favorite : Icons.favorite_border,
      'contribution_rank' =>
        active ? Icons.leaderboard : Icons.leaderboard_outlined,
      'event_flow' => active ? Icons.bolt : Icons.bolt_outlined,
      'settings' => active ? Icons.settings : Icons.settings_outlined,
      _ => active ? Icons.circle : Icons.circle_outlined,
    };
  }

  Widget buildChatList() {
    return Builder(
      builder: (context) => Obx(
        () => Stack(
          children: [
            ScrollConfiguration(
              behavior:
                  ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: RawScrollbar(
                key: const ValueKey('live-room-chat-scrollbar'),
                controller: controller.scrollController,
                // Keep the hint transient. A permanently visible thumb is
                // especially distracting while the live message list grows.
                thumbVisibility: false,
                trackVisibility: false,
                fadeDuration: const Duration(milliseconds: 220),
                timeToFade: const Duration(milliseconds: 500),
                // Only user-driven drag updates should wake the hint. Layout
                // and auto-follow updates from incoming messages stay quiet.
                notificationPredicate: (notification) {
                  if (notification.depth != 0) return false;
                  if (notification is ScrollUpdateNotification) {
                    return notification.dragDetails != null;
                  }
                  return true;
                },
                thickness: 4,
                radius: const Radius.circular(4),
                mainAxisMargin: 8,
                crossAxisMargin: 6,
                child: ListView.separated(
                  controller: controller.scrollController,
                  reverse: false,
                  separatorBuilder: (_, i) => SizedBox(
                    // *2与原来的EdgeInsets.symmetric(vertical: )做兼容
                    height:
                        AppSettingsController.instance.chatTextGap.value * 2,
                  ),
                  padding: AppStyle.edgeInsetsA12.copyWith(right: 18),
                  itemCount: controller.messages.length,
                  itemBuilder: (_, i) {
                    var item = controller.messages[i];
                    return buildMessageItem(item);
                  },
                ),
              ),
            ),
            if (controller.canReconnectComments.value)
              Positioned(
                left: 12,
                bottom: 12,
                child: IosGlassButton(
                  floating: true,
                  width: 116,
                  action: IosAction(
                    '重连弹幕',
                    'arrow.clockwise',
                    controller.reconnectComments,
                    showLabel: true,
                  ),
                  fallback: _buildGlassActionButton(
                    context,
                    label: '重连弹幕',
                    icon: Icons.refresh,
                    onPressed: controller.reconnectComments,
                  ),
                ),
              ),
            Visibility(
              visible: controller.disableAutoScroll.value,
              child: Positioned(
                right: 12,
                bottom: 12,
                child: IosGlassButton(
                  floating: true,
                  width: 88,
                  action: IosAction(
                    '最新',
                    'chevron.down',
                    controller.forceChatScrollToBottom,
                    showLabel: true,
                  ),
                  fallback: _buildGlassActionButton(
                    context,
                    label: '最新',
                    icon: Icons.expand_more,
                    onPressed: controller.forceChatScrollToBottom,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildLiveEventFlow() {
    return KeepAliveWrapper(
      child: Obx(() {
        if (!AppSettingsController.instance.liveEventFlowEnable.value) {
          return const AppEmptyWidget(message: "重点动态已关闭");
        }
        if (controller.liveEventFlows.isEmpty) {
          return const AppEmptyWidget(message: "暂未捕捉到重复动态");
        }
        return ListView.separated(
          padding: AppStyle.edgeInsetsA12,
          itemCount: controller.liveEventFlows.length,
          separatorBuilder: (_, i) => AppStyle.vGap8,
          itemBuilder: (_, i) {
            final item = controller.liveEventFlows[i];
            return ListTile(
              visualDensity: VisualDensity.compact,
              contentPadding: AppStyle.edgeInsetsL16.copyWith(right: 12),
              leading: const Icon(Remix.pulse_line),
              title: Text(
                item.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                "x${item.count}",
                style: Get.textTheme.titleMedium,
              ),
            );
          },
        );
      }),
    );
  }

  Widget buildMessageItem(LiveMessage message) {
    final remark = controller.getUserRemark(message.userName);
    return ChatMessageItem(
      message: message,
      remark: remark,
      onUserTap: () => controller.showUserActions(
        message.userName,
        messageContent: message.message,
      ),
      onUserLongPress: () => controller.copyUserName(message.userName),
    );
  }

  Widget buildSuperChats() {
    return KeepAliveWrapper(
      child: Obx(
        () => controller.superChats.isEmpty
            ? AppEmptyWidget(
                message: switch (controller.site.id) {
                  Constant.kXiaohongshu => "小红书醒目留言暂不可用",
                  Constant.kHuya => "当前直播间无头条内容",
                  _ => "当前直播间无 SC 内容",
                },
              )
            : ListView.separated(
                padding: AppStyle.edgeInsetsA12,
                itemCount: controller.superChats.length,
                separatorBuilder: (_, i) => AppStyle.vGap12,
                itemBuilder: (_, i) {
                  var item = controller.sortedSuperChats[i];
                  return SuperChatCard(
                    item,
                    remark: controller.getUserRemark(item.userName),
                    key: ValueKey(
                      item.id ??
                          "${item.userName}|${item.message}|${item.price}|${item.startTime.millisecondsSinceEpoch}",
                    ),
                    onExpire: () {
                      controller.removeSuperChats();
                    },
                    onUserTap: () => controller.showUserActions(
                      item.userName,
                      messageContent: item.message,
                    ),
                    onUserLongPress: () =>
                        controller.copyUserName(item.userName),
                  );
                },
              ),
      ),
    );
  }

  Widget buildSettings() {
    return ListView(
      padding: AppStyle.edgeInsetsA12,
      children: [
        Obx(
          () => Visibility(
            visible: controller.autoExitEnable.value,
            child: ListTile(
              leading: const Icon(Icons.timer_outlined),
              visualDensity: VisualDensity.compact,
              title: Text("${parseDuration(controller.countdown.value)}后自动关闭"),
            ),
          ),
        ),
        Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Text(
            "当前直播间",
            style: Get.textTheme.titleSmall,
          ),
        ),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsNumber(
                  title: "文字大小",
                  value:
                      AppSettingsController.instance.chatTextSize.value.toInt(),
                  min: 8,
                  max: 36,
                  onChanged: (e) {
                    AppSettingsController.instance
                        .setChatTextSize(e.toDouble());
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "气泡样式",
                  value: AppSettingsController.instance.chatBubbleStyle.value,
                  onChanged: (e) {
                    AppSettingsController.instance.setChatBubbleStyle(e);
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "重复弹幕过滤",
                  subtitle: "过滤短时间内重复出现的弹幕",
                  value: AppSettingsController.instance.danmuDedupeEnable.value,
                  onChanged: (e) {
                    AppSettingsController.instance.setDanmuDedupeEnable(e);
                  },
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Text(
            "更多设置",
            style: Get.textTheme.titleSmall,
          ),
        ),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SettingsAction(
                title: "网络诊断与播放信息",
                onTap: () => showQuickAccess(
                  controller,
                  openDiagnostics: true,
                ),
              ),
              AppStyle.divider,
              SettingsAction(
                title: "关键词屏蔽",
                onTap: controller.showDanmuShield,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "完整弹幕设置",
                onTap: () => Get.toNamed(RoutePath.kSettingsDanmu),
              ),
              AppStyle.divider,
              SettingsAction(
                title: "完整播放设置",
                onTap: () => Get.toNamed(RoutePath.kSettingsPlay),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget buildFollowList() {
    return KeepAliveWrapper(
      child: controller.buildFollowUserSelection(
        onClose: () {},
        scrollController: controller.liveRoomFollowScrollController,
        enableHoldPreview: true,
      ),
    );
  }

  void showMore() async {
    if (IosPanel.available) {
      final room = controller;
      final recording = room.recording;
      final requested = recording.requested;
      final listening = room.listeningMode.value;
      final result = await IosPanel.show(
        title: '更多',
        tag: 'playerSheet',
        items: [
          {
            'id': 'listen',
            'label': listening ? '返回视频' : '听直播',
            'enabled': room.canToggleListeningMode &&
                (room.liveStatus.value ||
                    room.player.state.playing ||
                    room.player.state.buffering),
          },
          {
            'id': 'play',
            'label': '播放调整',
            'subtitle':
                '${room.currentQualityInfo.value} · ${room.currentLineInfo.value}'
          },
          {
            'id': 'record',
            'label': requested ? '停止录制' : '录制直播',
            'enabled': !recording.busy || requested,
            if (recording.waitingToResume) 'subtitle': '等待播放恢复，点击取消续录'
          },
          {'id': 'screenshot', 'label': '截图'},
          {'id': 'pip', 'label': '小窗播放'},
          {'id': 'timer', 'label': '定时关闭'},
          {'id': 'share', 'label': '分享与链接'},
          {'id': 'diagnostics', 'label': '网络诊断与播放信息'},
        ],
      );
      final context = Get.context;
      if (room.isClosed || context == null || !context.mounted) return;
      if (result.handled) {
        switch (result.action) {
          case 'listen'
              when room.listeningMode.value == listening &&
                  room.canToggleListeningMode:
            await room.toggleListeningMode();
          case 'play':
            _showPlaybackActions();
          case 'record' when recording.requested == requested:
            await recording.toggle(context);
          case 'screenshot':
            room.saveScreenshot();
          case 'pip':
            room.enablePIP();
          case 'timer':
            room.showAutoExitSheet();
          case 'share':
            _showShareActions(
                sharePositionOrigin: _sharePositionOrigin(context));
          case 'diagnostics':
            showQuickAccess(room, openDiagnostics: true);
        }
        return;
      }
    }
    Utils.showModalBottomSheetSafe(
      context: Get.context!,
      constraints: const BoxConstraints(
        maxWidth: 600,
      ),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Utils.bottomSheetSafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            Obx(() {
              final listening = controller.listeningMode.value;
              final changing = controller.listeningModeChanging.value;
              final hasLivePlayback = controller.liveStatus.value ||
                  controller.player.state.playing ||
                  controller.player.state.buffering;
              final canToggle =
                  controller.canToggleListeningMode && hasLivePlayback;
              return ListTile(
                key: const ValueKey('live-listening-mode-entry'),
                leading: Icon(
                  listening ? Icons.videocam_outlined : Icons.headphones,
                ),
                title: Text(listening ? '返回视频' : '听直播'),
                trailing: changing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_right),
                enabled: canToggle,
                onTap: canToggle
                    ? () async {
                        Get.back();
                        await Future<void>.delayed(Duration.zero);
                        await controller.toggleListeningMode();
                      }
                    : null,
              );
            }),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text("播放调整"),
              subtitle: Text(
                "${controller.currentQualityInfo.value} · ${controller.currentLineInfo.value}",
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                _showPlaybackActions();
              },
            ),
            RecordingMenuTile(
              recording: controller.recording,
              closeMenu: () => Get.back(),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text("截图"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.saveScreenshot();
              },
            ),
            Visibility(
              visible: Platform.isAndroid || Platform.isIOS,
              child: ListTile(
                leading: const Icon(Icons.picture_in_picture),
                title: const Text("小窗播放"),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Get.back();
                  controller.enablePIP();
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text("定时关闭"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                controller.showAutoExitSheet();
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_outlined),
              title: const Text("分享与链接"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final shareOrigin = _sharePositionOrigin(context);
                Get.back();
                _showShareActions(sharePositionOrigin: shareOrigin);
              },
            ),
            ListTile(
              leading: const Icon(Icons.monitor_heart_outlined),
              title: const Text("网络诊断与播放信息"),
              subtitle: const Text("检查当前播放线路或查看播放器状态"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                showQuickAccess(controller, openDiagnostics: true);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showPlaybackActions() async {
    if (IosPanel.available) {
      final room = controller;
      final result = await IosPanel.show(
        title: '播放调整',
        tag: 'playerSheet',
        items: [
          {
            'id': 'quality',
            'label': '切换清晰度',
            'subtitle': room.currentQualityInfo.value
          },
          {
            'id': 'line',
            'label': '切换线路',
            'subtitle': room.currentLineInfo.value
          },
          {'id': 'scale', 'label': '画面尺寸'},
        ],
      );
      if (room.isClosed) return;
      if (result.handled) {
        switch (result.action) {
          case 'quality':
            showQualitesInfo(room);
          case 'line':
            showLinesInfo(room);
          case 'scale':
            showPlayerSettings(room);
        }
        return;
      }
    }
    Utils.showBottomSheet(
      title: "播放调整",
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: const Text("切换清晰度"),
            subtitle: Text(controller.currentQualityInfo.value),
            onTap: () {
              Get.back();
              controller.showQualitySheet();
            },
          ),
          ListTile(
            leading: const Icon(Icons.switch_video_outlined),
            title: const Text("切换线路"),
            subtitle: Text(controller.currentLineInfo.value),
            onTap: () {
              Get.back();
              controller.showPlayUrlsSheet();
            },
          ),
          ListTile(
            leading: const Icon(Icons.aspect_ratio_outlined),
            title: const Text("画面尺寸"),
            onTap: () {
              Get.back();
              controller.showPlayerSettingsSheet();
            },
          ),
        ],
      ),
    );
  }

  void _showShareActions({Rect? sharePositionOrigin}) async {
    if (IosPanel.available) {
      final room = controller;
      final result = await IosPanel.show(
        title: '分享与链接',
        tag: 'playerSheet',
        items: [
          {'id': 'share', 'label': '分享直播间'},
          {'id': 'copy', 'label': '复制直播链接'},
          if (AppSettingsController.instance.playerShowPlayUrl.value)
            {'id': 'url', 'label': '复制播放直链', 'subtitle': '复制当前清晰度和播放线路'},
          {'id': 'app', 'label': '在官方 APP 中打开'},
        ],
      );
      if (room.isClosed) return;
      if (result.handled) {
        switch (result.action) {
          case 'share':
            room.share(sharePositionOrigin: sharePositionOrigin);
          case 'copy':
            room.copyUrl();
          case 'url':
            room.copyPlayUrl();
          case 'app':
            room.openNaviteAPP();
        }
        return;
      }
    }
    Utils.showBottomSheet(
      title: "分享与链接",
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text("分享直播间"),
            onTap: () {
              Get.back();
              controller.share(sharePositionOrigin: sharePositionOrigin);
            },
          ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text("复制直播链接"),
            onTap: () {
              Get.back();
              controller.copyUrl();
            },
          ),
          Obx(
            () => AppSettingsController.instance.playerShowPlayUrl.value
                ? ListTile(
                    leading: const Icon(Icons.link),
                    title: const Text("复制播放直链"),
                    subtitle: const Text("复制当前清晰度和播放线路"),
                    onTap: () {
                      Get.back();
                      controller.copyPlayUrl();
                    },
                  )
                : const SizedBox.shrink(),
          ),
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text("在官方 APP 中打开"),
            onTap: () {
              Get.back();
              controller.openNaviteAPP();
            },
          ),
        ],
      ),
    );
  }

  String parseDuration(int sec) {
    // 转为时分秒
    var h = sec ~/ 3600;
    var m = (sec % 3600) ~/ 60;
    var s = sec % 60;
    if (h > 0) {
      return "${h.toString().padLeft(2, '0')}小时${m.toString().padLeft(2, '0')}分钟${s.toString().padLeft(2, '0')}秒";
    }
    if (m > 0) {
      return "${m.toString().padLeft(2, '0')}分钟${s.toString().padLeft(2, '0')}秒";
    }
    return "${s.toString().padLeft(2, '0')}秒";
  }
}
