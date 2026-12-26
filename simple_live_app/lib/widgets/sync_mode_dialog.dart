import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

/// null 表示取消或返回，false 表示合并，true 表示明确覆盖。
Future<bool?> chooseSyncMode(String label) async {
  final native = await IosPanel.show(
    title: '同步$label',
    message: '合并会保留接收设备上独有的数据，并同步已记录的标签增删。覆盖会替换接收设备上的同类数据。',
    kind: 'alert',
    actions: [
      {'id': 'overwrite', 'label': '覆盖', 'destructive': true},
      {'id': 'merge', 'label': '合并'},
    ],
  );
  if (native.handled) {
    return switch (native.action) {
      'overwrite' => true,
      'merge' => false,
      _ => null,
    };
  }
  return Utils.showDialogSafe<bool>(
    context: Get.context!,
    builder: (context) => AlertDialog(
      title: Text('同步$label'),
      content: const Text('合并会保留接收设备上独有的数据，并同步已记录的标签增删。覆盖会替换接收设备上的同类数据。'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('覆盖')),
        FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('合并')),
      ],
    ),
  );
}
