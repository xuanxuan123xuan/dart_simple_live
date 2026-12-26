import 'package:floating/floating.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/live_player_layout.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_playback_profile_policy.dart';
import 'package:simple_live_app/services/ohos_pip_service.dart';
import 'package:simple_live_app/services/ohos_playback_capabilities_service.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class PlaySettingsPage extends GetView<AppSettingsController> {
  const PlaySettingsPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("播放与网络"),
      ),
      body: ListView(
        padding: AppStyle.pagePadding(),
        children: [
          Padding(
            padding: AppStyle.edgeInsetsA12.copyWith(top: 0),
            child: Text(
              "播放器",
              style: Get.textTheme.titleSmall,
            ),
          ),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (defaultTargetPlatform != TargetPlatform.ohos)
                  Obx(
                    () => SettingsSwitch(
                      title: "硬件解码",
                      value: controller.hardwareDecode.value,
                      subtitle: "播放失败可尝试关闭此选项",
                      onChanged: (e) {
                        controller.setHardwareDecode(e);
                      },
                    ),
                  ),
                if (defaultTargetPlatform == TargetPlatform.iOS) ...[
                  AppStyle.divider,
                  Obx(
                    () => SettingsSwitch(
                      title: "原画省电优化",
                      subtitle: "限制渲染纹理不超过屏幕实际像素，不降低直播源清晰度；异常时可关闭",
                      value: controller.iosOriginalQualityPowerSaving.value,
                      onChanged: controller.setIosOriginalQualityPowerSaving,
                    ),
                  ),
                ],
                if (defaultTargetPlatform == TargetPlatform.android) ...[
                  AppStyle.divider,
                  Obx(
                    () => SettingsSwitch(
                      title: "播放器兼容模式",
                      subtitle:
                          "适用于部分设备出现黑屏、无画面、播放卡顿等问题。启用后使用 MediaCodec 嵌入式渲染。",
                      value: controller.playerCompatMode.value,
                      onChanged: (e) {
                        controller.setPlayerCompatMode(e);
                      },
                    ),
                  ),
                ],
                if (defaultTargetPlatform != TargetPlatform.ohos)
                  AppStyle.divider,
                Obx(
                  () => SettingsMenu<int>(
                    title: "画面尺寸",
                    value: controller.scaleMode.value,
                    valueMap: const {
                      0: "适应",
                      1: "拉伸",
                      2: "铺满",
                      3: "16:9",
                      4: "4:3",
                    },
                    onChanged: (e) {
                      controller.setScaleMode(e);
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsMenu<LivePlayerLayoutMode>(
                    title: "抖音双屏布局",
                    subtitle: "自动按直播流比例显示，或手动指定方向",
                    value: controller.dualScreenLayoutMode.value,
                    valueMap: {
                      for (final mode in LivePlayerLayoutMode.values)
                        mode: mode.label,
                    },
                    onChanged: controller.setDualScreenLayoutMode,
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "使用HTTPS链接",
                    subtitle: "将http链接替换为https",
                    value: controller.playerForceHttps.value,
                    onChanged: (e) {
                      controller.setPlayerForceHttps(e);
                    },
                  ),
                ),
                if (PlatformUtils.supportsPlayerGestures) ...[
                  AppStyle.divider,
                  Obx(
                    () => SettingsSwitch(
                      title: "滑动调节音量/亮度",
                      subtitle: "播放页左右两侧上下滑动调节亮度和音量",
                      value: controller.playerGestureControlEnable.value,
                      onChanged: (e) {
                        controller.setPlayerGestureControlEnable(e);
                      },
                    ),
                  ),
                ],
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "允许后台继续播放",
                    subtitle: "听直播支持后台及息屏；普通视频按此开关执行",
                    value: controller.allowBackgroundPlayback.value,
                    onChanged: (e) {
                      controller.setAllowBackgroundPlayback(e);
                    },
                  ),
                ),
                if (defaultTargetPlatform == TargetPlatform.ohos) ...[
                  AppStyle.divider,
                  Obx(
                    () => SettingsSwitch(
                      title: "网络波动时自动降低清晰度",
                      subtitle: "仅在多次独立缓冲后降一档，切换房间后重新判断",
                      value: controller.ohosAutoQualityDegrade.value,
                      onChanged: controller.setOhosAutoQualityDegrade,
                    ),
                  ),
                  AppStyle.divider,
                  Obx(
                    () => SettingsSwitch(
                      title: "网络波动提示",
                      subtitle: "持续缓冲时检测当前播放端点并显示结果",
                      value: controller.ohosNetworkFluctuationNotice.value,
                      onChanged: controller.setOhosNetworkFluctuationNotice,
                    ),
                  ),
                  _OhosPlaybackProfileSection(controller: controller),
                ],
              ],
            ),
          ),
          Padding(
            padding: AppStyle.edgeInsetsA12.copyWith(top: 24),
            child: Text(
              "直播间",
              style: Get.textTheme.titleSmall,
            ),
          ),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Obx(
                  () => SettingsSwitch(
                    title: "进入直播间自动全屏",
                    value: controller.autoFullScreen.value,
                    onChanged: (e) {
                      controller.setAutoFullScreen(e);
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "关播后自动换下一个直播间",
                    subtitle: "当前房间确认已下播后，自动切到关注列表里下一个正在直播的房间",
                    value: controller.autoSwitchNextOnLiveEnd.value,
                    onChanged: (e) {
                      controller.setAutoSwitchNextOnLiveEnd(e);
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "播放失败后自动换下一个直播间",
                    subtitle: "当前房间重试和线路切换都失败后，自动切到下一个正在直播的房间",
                    value: controller.autoSwitchNextOnPlaybackFailure.value,
                    onChanged: (e) {
                      controller.setAutoSwitchNextOnPlaybackFailure(e);
                    },
                  ),
                ),
                _PipSettingsSection(controller: controller),
                Obx(
                  () => SettingsSwitch(
                    title: "播放器中显示SC",
                    value: controller.playershowSuperChat.value,
                    onChanged: (e) {
                      controller.setPlayerShowSuperChat(e);
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "显示“复制播放直链”",
                    subtitle: "开启后在直播间更多功能中显示；复制当前实际清晰度和线路",
                    value: controller.playerShowPlayUrl.value,
                    onChanged: controller.setPlayerShowPlayUrl,
                  ),
                ),
              ],
            ),
          ),
          if (PlatformUtils.supportsHoldPreview) ...[
            Padding(
              padding: AppStyle.edgeInsetsA12.copyWith(top: 24),
              child: Text(
                "关注列表长按预览",
                style: Get.textTheme.titleSmall,
              ),
            ),
            SettingsCard(
              child: Obx(
                () => SettingsSwitch(
                  title: "长按预览时播放声音",
                  subtitle: "关闭时预览小窗保持静音，不影响正在观看的直播",
                  value: controller.liveRoomHoldPreviewAudio.value,
                  onChanged: controller.setLiveRoomHoldPreviewAudio,
                ),
              ),
            ),
          ],
          Padding(
            padding: AppStyle.edgeInsetsA12.copyWith(top: 24),
            child: Text(
              "清晰度",
              style: Get.textTheme.titleSmall,
            ),
          ),
          SettingsCard(
            child: Column(
              children: [
                Obx(
                  () => SettingsMenu<int>(
                    title: "默认清晰度",
                    value: controller.qualityLevel.value,
                    valueMap: const {
                      0: "最低",
                      1: "中等",
                      2: "最高",
                    },
                    onChanged: (e) {
                      controller.setQualityLevel(e);
                    },
                  ),
                ),
                // 当前 Windows 网络插件只能识别 Wi-Fi 和以太网。
                if (defaultTargetPlatform != TargetPlatform.windows) ...[
                  AppStyle.divider,
                  Obx(
                    () => SettingsMenu<int>(
                      title: "数据网络清晰度",
                      value: controller.qualityLevelCellular.value,
                      valueMap: const {
                        0: "最低",
                        1: "中等",
                        2: "最高",
                      },
                      onChanged: (e) {
                        controller.setQualityLevelCellular(e);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: AppStyle.edgeInsetsA12.copyWith(top: 24),
            child: Text(
              "聊天区",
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
                    value: controller.chatTextSize.value.toInt(),
                    min: 8,
                    max: 36,
                    onChanged: (e) {
                      controller.setChatTextSize(e.toDouble());
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsNumber(
                    title: "上下间隔",
                    value: controller.chatTextGap.value.toInt(),
                    min: 0,
                    max: 12,
                    onChanged: (e) {
                      controller.setChatTextGap(e.toDouble());
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    title: "气泡样式",
                    value: controller.chatBubbleStyle.value,
                    onChanged: (e) {
                      controller.setChatBubbleStyle(e);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OhosPlaybackProfileSection extends StatefulWidget {
  const _OhosPlaybackProfileSection({required this.controller});

  final AppSettingsController controller;

  @override
  State<_OhosPlaybackProfileSection> createState() =>
      _OhosPlaybackProfileSectionState();
}

class _OhosPlaybackProfileSectionState
    extends State<_OhosPlaybackProfileSection> {
  late final Future<OhosPlaybackCapabilities> _capabilities =
      OhosPlaybackCapabilitiesService.instance.getCapabilities(refresh: true);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<OhosPlaybackCapabilities>(
      future: _capabilities,
      builder: (context, snapshot) {
        // Do not expose a preference that the native bridge cannot actually
        // honor. Capability failures are intentionally fail-closed.
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.data?.lowLatencyExperimentalSupported != true) {
          return const SizedBox.shrink();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppStyle.divider,
            Obx(
              () => SettingsMenu<String>(
                title: "播放缓冲策略",
                subtitle: _subtitleFor(
                  widget.controller.ohosPlaybackProfile.value,
                ),
                value: widget.controller.ohosPlaybackProfile.value,
                valueMap: const {
                  AppSettingsController.kOhosPlaybackProfileStable: "稳定",
                  AppSettingsController
                      .kOhosPlaybackProfileLowLatencyExperimental: "低延迟（实验）",
                },
                onChanged: widget.controller.setOhosPlaybackProfile,
              ),
            ),
            Padding(
              padding: AppStyle.edgeInsetsH16.copyWith(bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  "低延迟（实验）仅对 HTTP-FLV 生效，可能增加首帧失败、缓冲和耗电；异常时会在当前播放会话内回退稳定档。实际生效档位以当前播放会话为准。",
                  style: Get.textTheme.bodySmall?.copyWith(
                    color: Colors.grey,
                  ),
                ),
              ),
            ),
            _buildEffectiveProfileLabel(),
          ],
        );
      },
    );
  }

  String _subtitleFor(String profile) {
    if (profile ==
        AppSettingsController.kOhosPlaybackProfileLowLatencyExperimental) {
      return "当前偏好：低延迟（实验）；仅 HTTP-FLV 生效，异常时自动回退稳定档";
    }
    return "当前偏好：稳定；优先保证起播和连续播放";
  }

  Widget _buildEffectiveProfileLabel() {
    final style = Get.textTheme.bodySmall?.copyWith(color: Colors.grey);
    final padding = AppStyle.edgeInsetsH16.copyWith(bottom: 8);
    // 无活动直播间时 LiveRoomController 未注册，builder 读不到任何 Rx，
    // 此时套 Obx 会抛 improper use 异常，release 下渲染成灰色错误块，故直接给静态文案。
    if (!Get.isRegistered<LiveRoomController>()) {
      return Padding(
        padding: padding,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text("本次会话实际生效：暂无活动播放会话", style: style),
        ),
      );
    }
    final roomController = Get.find<LiveRoomController>();
    return Obx(
      () => Padding(
        padding: padding,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(_labelFromController(roomController), style: style),
        ),
      ),
    );
  }

  String _labelFromController(LiveRoomController roomController) {
    final status = roomController.ohosPlaybackProfileStatus.value;
    final reason = roomController.ohosPlaybackProfileReason.value;
    if (reason == OhosPlaybackProfileDecisionReason.sessionFallback.name) {
      return "本次会话实际生效：稳定（实验档已回退）";
    }
    return "本次会话实际生效：$status";
  }
}

class _PipSettingsSection extends StatefulWidget {
  const _PipSettingsSection({required this.controller});

  final AppSettingsController controller;

  @override
  State<_PipSettingsSection> createState() => _PipSettingsSectionState();
}

class _PipSettingsSectionState extends State<_PipSettingsSection> {
  late final Future<PipCapabilities> _capabilities = _loadCapabilities();

  Future<PipCapabilities> _loadCapabilities() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        return await Floating().isPipAvailable
            ? PipCapabilities.supported
            : PipCapabilities.unsupported;
      } catch (_) {
        return PipCapabilities.unsupported;
      }
    }
    if (defaultTargetPlatform == TargetPlatform.ohos) {
      return OhosPipService.instance.getCapabilities(refresh: true);
    }
    return PipCapabilities.unsupported;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PipCapabilities>(
      future: _capabilities,
      builder: (context, snapshot) {
        final capabilities = snapshot.data ?? PipCapabilities.unsupported;
        final showHideDanmaku = capabilities.pipCanHideDanmaku;
        final showAutoOnLeave = capabilities.pipAutoOnLeaveSupported;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppStyle.divider,
            if (showHideDanmaku)
              Obx(
                () => SettingsSwitch(
                  title: "进入小窗隐藏弹幕",
                  value: widget.controller.pipHideDanmu.value,
                  onChanged: widget.controller.setPIPHideDanmu,
                ),
              ),
            if (showHideDanmaku && showAutoOnLeave) AppStyle.divider,
            if (showAutoOnLeave)
              Obx(
                () => SettingsSwitch(
                  title: "退出时自动小窗",
                  subtitle: "按 Home 键或系统手势退到后台时进入小窗；应用内返回仍回到主页",
                  value: widget.controller.autoPipOnExit.value,
                  onChanged: widget.controller.setAutoPipOnExit,
                ),
              ),
            if (showHideDanmaku || showAutoOnLeave) AppStyle.divider,
          ],
        );
      },
    );
  }
}
