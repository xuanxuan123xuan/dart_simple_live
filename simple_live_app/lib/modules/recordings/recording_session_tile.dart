import 'package:flutter/material.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/recordings/recording_preferences.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';

class RecordingSessionTile extends StatelessWidget {
  const RecordingSessionTile({
    required this.session,
    required this.onDelete,
    required this.onExport,
    required this.onCancelExport,
    required this.onShare,
    required this.onSaveAs,
    required this.onPlay,
    required this.onCompose,
    required this.onShareMaterials,
    this.operationBusy = false,
    this.videoOnly = false,
    super.key,
  });

  final RecordingSession session;
  final bool operationBusy;
  final bool videoOnly;
  final VoidCallback onDelete;
  final VoidCallback onExport;
  final VoidCallback onCancelExport;
  final VoidCallback onShare;
  final VoidCallback onSaveAs;
  final VoidCallback onPlay;
  final VoidCallback onCompose;
  final VoidCallback onShareMaterials;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = operationBusy ||
        session.status == RecordingStatus.recording ||
        session.status == RecordingStatus.exporting ||
        session.status == RecordingStatus.queued;
    final hasFile = (session.outputPath?.isNotEmpty ?? false) &&
        session.fileState != RecordingFileState.missing;
    final retained = videoOnly &&
        hasFile &&
        session.status == RecordingStatus.failed &&
        session.exportBurnDanmaku;
    final canExport = !busy &&
        !retained &&
        (session.status == RecordingStatus.ready ||
            session.status == RecordingStatus.interrupted ||
            session.status == RecordingStatus.failed);
    final status = retained
        ? '原视频已保留'
        : switch (session.status) {
            RecordingStatus.recording => '录制中',
            RecordingStatus.interrupted => '录制中断',
            RecordingStatus.ready => '等待导出',
            RecordingStatus.queued => '等待处理',
            RecordingStatus.exporting => '正在导出',
            RecordingStatus.complete => '已保存',
            RecordingStatus.failed => '保存失败',
          };
    final statusColor =
        retained ? theme.colorScheme.primary : _statusColor(context);
    final error = session.error;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  session.roomTitle.isEmpty ? '直播录制' : session.roomTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 12),
              Text(status,
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: statusColor)),
            ]),
            const SizedBox(height: 6),
            DefaultTextStyle(
              style: theme.textTheme.bodySmall!
                  .copyWith(color: theme.colorScheme.onSurfaceVariant),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(Utils.parseTime(session.createdAt.toLocal())),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.schedule_outlined,
                        size: 15, color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    if (session.status == RecordingStatus.recording)
                      StreamBuilder<int>(
                        stream: Stream.periodic(
                            const Duration(seconds: 1), (i) => i),
                        builder: (context, _) => Text(_formatDuration(
                            DateTime.now()
                                .difference(session.createdAt)
                                .inMilliseconds)),
                      )
                    else
                      Text(_formatDuration(session.durationMs)),
                  ]),
                  if (!videoOnly) Text(recordingModeLabel(session.mode)),
                ],
              ),
            ),
            if (error != null &&
                error.isNotEmpty &&
                !retained &&
                session.status != RecordingStatus.complete)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(error,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: statusColor)),
              ),
            if (session.status == RecordingStatus.exporting)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(value: session.exportProgress),
              ),
            if (!busy || session.status == RecordingStatus.exporting) ...[
              const SizedBox(height: 12),
              const Divider(height: 1),
              Row(children: [
                if (session.status == RecordingStatus.exporting)
                  TextButton(
                      onPressed: operationBusy ? null : onCancelExport,
                      child: const Text('取消导出'))
                else if (!busy) ...[
                  if (hasFile && videoOnly)
                    TextButton.icon(
                      onPressed: onSaveAs,
                      icon: const Icon(Icons.save_alt, size: 20),
                      label: const Text('另存为'),
                    )
                  else if (canExport)
                    TextButton(
                      onPressed: onExport,
                      child: Text(session.status == RecordingStatus.ready
                          ? '导出'
                          : '重试导出'),
                    ),
                  const Spacer(),
                  if (hasFile) ...[
                    if (!videoOnly) ...[
                      IconButton(
                          tooltip: '播放',
                          onPressed: onPlay,
                          icon: const Icon(Icons.play_arrow)),
                      IconButton(
                          tooltip: '另存为',
                          onPressed: onSaveAs,
                          icon: const Icon(Icons.save_alt)),
                    ],
                    IconButton(
                        tooltip: '分享',
                        onPressed: onShare,
                        icon: const Icon(Icons.share_outlined)),
                  ],
                  IconButton(
                      tooltip: '删除录制',
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline)),
                ],
              ]),
              if (!videoOnly &&
                  !busy &&
                  session.mode != RecordingMode.videoOnly)
                Wrap(children: [
                  if (session.timelineConfirmed && !session.captureFailed)
                    TextButton(onPressed: onCompose, child: const Text('合成弹幕')),
                  TextButton(
                      onPressed: onShareMaterials, child: const Text('导出弹幕素材')),
                ]),
            ],
          ],
        ),
      ),
    );
  }

  Color _statusColor(BuildContext context) => switch (session.status) {
        RecordingStatus.recording => Colors.red,
        RecordingStatus.interrupted ||
        RecordingStatus.failed =>
          Theme.of(context).colorScheme.error,
        RecordingStatus.exporting ||
        RecordingStatus.queued =>
          Theme.of(context).colorScheme.primary,
        _ => Theme.of(context).colorScheme.secondary,
      };

  String _formatDuration(int milliseconds) {
    if (milliseconds <= 0) return '时长未知';
    if (milliseconds < 1000) return '不足 1 秒';
    final seconds = Duration(milliseconds: milliseconds).inSeconds;
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remainingSeconds = seconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${remainingSeconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${remainingSeconds.toString().padLeft(2, '0')}';
  }
}
