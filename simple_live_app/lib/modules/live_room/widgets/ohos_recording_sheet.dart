import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/ohos_recording_setting_tile.dart';
import 'package:simple_live_app/routes/route_path.dart';

void showOhosRecordingSheet(LiveRoomController controller) {
  Utils.showBottomSheet(
    title: '直播录制',
    child: _OhosRecordingSheet(controller: controller),
  );
}

class _OhosRecordingSheet extends StatelessWidget {
  const _OhosRecordingSheet({required this.controller});

  final LiveRoomController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller.recordingCoordinator,
      builder: (context, _) {
        final recording = controller.recordingCoordinator;
        final unavailable = controller.ohosRecordingUnavailableReason;
        final capabilityStatus = controller.ohosRecordingCapabilityStatus;
        final active = recording.active;
        final busy = recording.busy;
        final waiting = recording.waitingToResume;
        return ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: Icon(
                active
                    ? Icons.stop_circle_outlined
                    : Icons.fiber_manual_record_outlined,
                color: active ? Colors.redAccent : null,
              ),
              title: Text(
                waiting
                    ? '取消续录'
                    : busy
                        ? '正在处理录制'
                        : active
                            ? '停止并保存'
                            : '开始录制',
              ),
              subtitle: Text(
                waiting
                    ? '本段已保存，等待新线路出画'
                    : busy
                        ? '请稍候'
                        : active
                            ? '停止后可在录制文件中查看'
                            : capabilityStatus ??
                                unavailable ??
                                '按当前播放器线路录制，离开直播间时自动保存',
              ),
              enabled: !busy && (active || waiting || unavailable == null),
              onTap: (!busy && (active || waiting || unavailable == null))
                  ? () => controller.toggleOhosRecording(context)
                  : null,
            ),
            OhosResumeRecordingTile(controller: controller),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.video_library_outlined),
              title: const Text('录制文件'),
              subtitle: const Text('查看、另存或分享录制的视频'),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kRecordings);
              },
            ),
          ],
        );
      },
    );
  }
}
