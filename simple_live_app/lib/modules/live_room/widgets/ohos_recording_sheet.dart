import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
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
                busy ? '正在处理录制' : active ? '停止并保存' : '开始录制',
              ),
              subtitle: Text(
                busy
                    ? '请等待播放器 source 完成切换'
                    : active
                    ? '关闭录制后由播放器 Native source 完成收尾'
                    : capabilityStatus ??
                        unavailable ??
                        '按当前播放器线路录制，离开直播间时自动保存',
              ),
              enabled: !busy && (active || unavailable == null),
              onTap: (!busy && (active || unavailable == null))
                  ? () => controller.toggleOhosRecording(context)
                  : null,
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.video_library_outlined),
              title: const Text('录制文件'),
              subtitle: const Text('查看实际 RecordingService session'),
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
