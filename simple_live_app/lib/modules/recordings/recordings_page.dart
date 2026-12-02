import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/recordings/recording_player_page.dart';
import 'package:simple_live_app/modules/recordings/recording_preferences.dart';
import 'package:simple_live_app/modules/recordings/recording_session_tile.dart';
import 'package:simple_live_app/services/ohos_document_service.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:simple_live_app/services/recording/recording_service.dart';

class RecordingsPage extends StatefulWidget {
  const RecordingsPage({super.key, this.service});

  final RecordingService? service;

  @override
  State<RecordingsPage> createState() => _RecordingsPageState();
}

class _RecordingsPageState extends State<RecordingsPage> {
  late final RecordingService _service =
      widget.service ?? RecordingService.instance;
  final Set<String> _busy = <String>{};
  Directory? _directory;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final directory = await resolveRecordingDirectory(create: true);
      await _service.initialize(directory.path);
      if (!mounted) return;
      setState(() {
        _directory = directory;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '读取录制列表失败：$error';
        _loading = false;
      });
    }
  }

  Future<void> _run(RecordingSession session, Future<void> Function() action,
      String failure) async {
    if (!_busy.add(session.id)) return;
    if (mounted) setState(() {});
    try {
      await _service.withSessionFiles(session.id, (_) => action());
    } catch (error) {
      SmartDialog.showToast('$failure：$error');
    } finally {
      _busy.remove(session.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _delete(RecordingSession session) async {
    final confirmed = await Utils.showDialogSafe<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除录制'),
        content: Text(session.roomTitle.isEmpty ? '确认删除这份录制吗？' :
            '确认删除“${session.roomTitle}”吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirmed == true) {
      await _run(session, () => _service.deleteSession(session.id), '删除失败');
    }
  }

  Future<String> _output(RecordingSession session) async {
    final path = session.outputPath;
    if (path == null || path.isEmpty || !await File(path).exists()) {
      throw StateError('录制文件不存在');
    }
    return path;
  }

  Future<void> _export(RecordingSession session) => _run(
        session,
        () => _service.exportSession(session.id,
            burnDanmaku: session.exportBurnDanmaku),
        '导出失败',
      );

  Future<void> _share(RecordingSession session) => _run(session, () async {
        final path = _service.savesOriginalOnly &&
                session.fileState == RecordingFileState.raw
            ? (await _service.originalFile(session)).path
            : await _output(session);
        await OhosDocumentService.shareFile(path, title: p.basename(path));
      }, '分享失败');

  Future<void> _saveAs(RecordingSession session) => _run(session, () async {
        if (!Utils.isOhos) throw UnsupportedError('仅鸿蒙文件导出可用');
        final original = await _service.originalFile(session);
        final saved = await OhosDocumentService.saveFile(
          original,
          fileName: '录制-${session.id}.mkv',
        );
        if (saved) SmartDialog.showToast('录制已导出');
      }, '导出失败');

  Future<void> _play(RecordingSession session) => _run(session, () async {
        final path = await _service.playbackPath(session);
        if (!mounted) return;
        final lifetime = RecordingPlaybackLifetime();
        try {
          await Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => RecordingPlayerPage(
              path: path,
              title: session.roomTitle.isEmpty ? '录制回放' : session.roomTitle,
              lifetime: lifetime,
            ),
          ));
        } finally {
          await lifetime.close();
        }
      }, '播放失败');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('录制文件'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => setState(() {
                  _loading = true;
                  unawaited(_load());
                }),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _service,
        builder: (context, _) {
          if (_loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_error != null) {
            return Center(child: Text(_error!));
          }
          final sessions = _service.sessions;
          final originalOnly = Utils.isOhos && _service.savesOriginalOnly;
          if (sessions.isEmpty) {
            return Center(
              child: Text(_directory == null ? '暂无录制文件' :
                  '暂无录制文件\n${_directory!.path}', textAlign: TextAlign.center),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: sessions.length + (originalOnly ? 1 : 0),
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              if (originalOnly && index == 0) {
                return const Text(
                  '退出直播间后可在此回放。鸿蒙支持导出原始 MKV，暂不支持 MP4、弹幕时间轴、弹幕数据导出和烧录。',
                );
              }
              final session = sessions[index - (originalOnly ? 1 : 0)];
              final busy = _busy.contains(session.id) ||
                  _service.isScanningDirectory || _service.isFinalizing(session.id);
              return RecordingSessionTile(
                session: session,
                operationBusy: busy,
                originalOnly: originalOnly,
                onDelete: () => _delete(session),
                onExport: () => _export(session),
                onCancelExport: () => _service.cancelExport(session.id),
                onShare: () => _share(session),
                onSaveAs: () => _saveAs(session),
                onPlay: () => _play(session),
                onCompose: () => _run(session,
                    () => _service.exportSession(session.id, burnDanmaku: true),
                    '合成失败'),
                onShareMaterials: () => SmartDialog.showToast('鸿蒙暂不支持弹幕素材打包'),
              );
            },
          );
        },
      ),
    );
  }
}
