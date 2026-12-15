import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';

/// Recording switch shown inside the room's player settings menu.
///
/// The fullscreen top bar no longer carries a record button: the same
/// recording intent is exposed here so the three-dot settings stay the single
/// entry point, matching the upstream player settings layout.
class OhosRecordingSettingTile extends StatelessWidget {
  const OhosRecordingSettingTile({
    required this.controller,
    this.closeMenu,
    this.contentPadding,
    super.key,
  });

  final LiveRoomController controller;

  /// Closes the hosting menu before the recording mode dialog opens.
  final VoidCallback? closeMenu;
  final EdgeInsets? contentPadding;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller.recordingCoordinator,
      builder: (context, _) {
        final recording = controller.recordingCoordinator;
        final active = recording.active;
        final busy = recording.busy;
        final unavailable = controller.ohosRecordingUnavailableReason;
        final waiting = recording.waitingToResume;
        final canToggle = !busy && (active || waiting || unavailable == null);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          SwitchListTile(
            key: const ValueKey('live-room-recording-setting'),
            value: recording.requested,
            onChanged: canToggle
                ? (_) async {
                    final pageContext =
                        Navigator.of(context, rootNavigator: true).context;
                    closeMenu?.call();
                    await Future<void>.delayed(Duration.zero);
                    if (pageContext.mounted) {
                      await controller.toggleOhosRecording(pageContext);
                    }
                  }
                : null,
            secondary: Icon(
              Icons.fiber_manual_record,
              color: recording.requested ? Colors.redAccent : null,
            ),
            title: const Text('录制直播'),
            subtitle: Text(
              waiting
                  ? '等待新线路出画，关闭开关可取消续录'
                  : busy
                      ? '正在处理录制'
                      : active
                          ? '关闭开关停止并保存本段录制'
                          : unavailable ??
                              controller.ohosRecordingCapabilityStatus ??
                              '按当前播放器线路录制，离开直播间时自动保存',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            contentPadding: contentPadding,
            visualDensity: VisualDensity.compact,
          ),
          OhosResumeRecordingTile(
              controller: controller, contentPadding: contentPadding),
        ]);
      },
    );
  }
}

class OhosResumeRecordingTile extends StatelessWidget {
  const OhosResumeRecordingTile(
      {required this.controller, this.contentPadding, super.key});

  final LiveRoomController controller;
  final EdgeInsets? contentPadding;

  @override
  Widget build(BuildContext context) {
    final recording = controller.recordingCoordinator;
    return SwitchListTile(
      title: const Text('切线后分段续录'),
      subtitle: const Text('仅本次直播间生效，切线或重连后另存新文件'),
      value: recording.continueOnSwitch,
      onChanged: recording.busy ? null : recording.setContinueOnSwitch,
      contentPadding: contentPadding,
      visualDensity: VisualDensity.compact,
    );
  }
}
