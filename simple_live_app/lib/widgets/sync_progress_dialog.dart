import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_core/simple_live_core.dart';

class SyncProgressDialog {
  static const _tag = "sync_progress_dialog";
  static final ValueNotifier<SyncProgress> _progress =
      ValueNotifier<SyncProgress>(
    const SyncProgress(stage: "同步中"),
  );
  static int _generation = 0;
  static bool _native = false;

  static List<Map<String, Object>> _items(SyncProgress progress) => [
        {
          'id': 'progress',
          'kind': 'progress',
          'label': progress.total > 0
              ? '${progress.current}/${progress.total}'
              : '--/--',
          'subtitle': progress.displayMessage,
          if (!progress.isIndeterminate) 'value': progress.percent,
        },
      ];

  static void show(SyncProgress progress) {
    if (_native) {
      update(progress);
      return;
    }
    _progress.value = progress;
    final generation = ++_generation;
    if (IosPanel.available) {
      _native = true;
      unawaited(IosPanel.show(
        title: progress.stage,
        kind: 'sheet',
        tag: _tag,
        dismissible: false,
        items: _items(progress),
      ).then((result) {
        if (generation == _generation) {
          _native = false;
          if (!result.handled) _showFlutter();
        }
      }));
      return;
    }
    _native = false;
    _showFlutter();
  }

  static void _showFlutter() {
    SmartDialog.show(
      tag: _tag,
      keepSingle: true,
      clickMaskDismiss: false,
      backType: SmartBackType.block,
      builder: (_) => ValueListenableBuilder<SyncProgress>(
        valueListenable: _progress,
        builder: (_, value, __) => _SyncProgressDialogBody(progress: value),
      ),
    );
  }

  static void update(SyncProgress progress) {
    _progress.value = progress;
    if (_native) {
      unawaited(IosPanel.update(_tag,
          title: progress.stage, items: _items(progress)));
    }
  }

  static void dismiss() {
    ++_generation;
    if (_native) {
      _native = false;
      unawaited(IosPanel.dismiss(_tag));
    }
    SmartDialog.dismiss(tag: _tag);
  }
}

class _SyncProgressDialogBody extends StatelessWidget {
  final SyncProgress progress;

  const _SyncProgressDialogBody({required this.progress});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progressText =
        progress.total > 0 ? "${progress.current}/${progress.total}" : "--/--";
    return Container(
      width: 320,
      padding: AppStyle.edgeInsetsA24,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: AppStyle.radius8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  progress.stage,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text(
                progressText,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
          AppStyle.vGap12,
          LinearProgressIndicator(
            value: progress.isIndeterminate ? null : progress.percent,
          ),
          AppStyle.vGap12,
          Text(
            progress.displayMessage,
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
