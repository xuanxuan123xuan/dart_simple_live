import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/services/ohos_document_service.dart';
import 'package:simple_live_app/services/recording/live_stream_recording.dart';
import 'package:simple_live_app/services/recording/ohos_recording_directory.dart';

void showOhosRecordingSheet(LiveRoomController controller) {
  Utils.showBottomSheet(
    title: '直播录制',
    child: _OhosRecordingSheet(controller: controller),
  );
}

class _OhosRecordingSheet extends StatefulWidget {
  const _OhosRecordingSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_OhosRecordingSheet> createState() => _OhosRecordingSheetState();
}

class _OhosRecordingSheetState extends State<_OhosRecordingSheet> {
  late Future<List<File>> _files;
  late Worker _recordingStateWorker;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _files = _loadFiles();
    _recordingStateWorker = ever(widget.controller.ohosRecordingState, (state) {
      if (state == OhosRecordingState.idle) {
        setState(() => _files = _loadFiles());
      }
    });
  }

  @override
  void dispose() {
    _recordingStateWorker.dispose();
    super.dispose();
  }

  Future<List<File>> _loadFiles() async {
    final directory = await getOhosRecordingDirectory();
    if (!await directory.exists()) return [];
    final files = await directory
        .list(followLinks: false)
        .where((entry) =>
            entry is File &&
            LiveStreamRecording.extensions
                .any((extension) => entry.path.endsWith('.$extension')))
        .cast<File>()
        .toList();
    return files..sort((left, right) => right.path.compareTo(left.path));
  }

  Future<void> _export(File file) async {
    setState(() => _busy = true);
    try {
      if (await OhosDocumentService.saveFile(file)) {
        SmartDialog.showToast('录制已导出');
      }
    } on Exception {
      SmartDialog.showToast('录制导出失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(File file) async {
    final confirmed = await Utils.showDialogSafe<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这份录制？'),
        content: Text(file.uri.pathSegments.last),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await file.delete();
      if (mounted) setState(() => _files = _loadFiles());
    } on FileSystemException {
      SmartDialog.showToast('录制删除失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildRecordingAction() {
    final controller = widget.controller;
    return Obx(() {
      final state = controller.ohosRecordingState.value;
      final unavailable = state == OhosRecordingState.idle
          ? controller.ohosRecordingUnavailableReason
          : null;
      return ListTile(
        leading: Icon(
          state == OhosRecordingState.idle
              ? Icons.fiber_manual_record_outlined
              : Icons.stop_circle_outlined,
          color:
              state == OhosRecordingState.recording ? Colors.redAccent : null,
        ),
        title: Text(switch (state) {
          OhosRecordingState.idle => '开始录制',
          OhosRecordingState.starting => '正在连接直播流',
          OhosRecordingState.recording => '停止并保存',
          OhosRecordingState.stopping => '正在保存录制',
        }),
        subtitle: Text(unavailable ??
            switch (state) {
              OhosRecordingState.idle => '按当前线路录制，离开直播间时自动保存',
              OhosRecordingState.starting => '点击取消',
              OhosRecordingState.recording => '录制中',
              OhosRecordingState.stopping => '正在写入本地文件',
            }),
        enabled: unavailable == null && state != OhosRecordingState.stopping,
        onTap: switch (state) {
          OhosRecordingState.idle when unavailable == null =>
            controller.startOhosRecording,
          OhosRecordingState.starting ||
          OhosRecordingState.recording =>
            controller.stopOhosRecording,
          _ => null,
        },
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<File>>(
      future: _files,
      builder: (context, snapshot) => ListView(
        shrinkWrap: true,
        children: [
          _buildRecordingAction(),
          const Divider(),
          if (snapshot.hasError)
            const ListTile(title: Text('无法读取录制文件'))
          else if (!snapshot.hasData)
            const Center(child: CircularProgressIndicator())
          else if (snapshot.data!.isEmpty)
            const ListTile(title: Text('暂无录制文件'))
          else
            for (final file in snapshot.data!)
              ListTile(
                title: Text(file.uri.pathSegments.last,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '导出录制',
                      onPressed: _busy ? null : () => _export(file),
                      icon: const Icon(Icons.file_download_outlined),
                    ),
                    IconButton(
                      tooltip: '删除录制',
                      onPressed: _busy ? null : () => _delete(file),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
