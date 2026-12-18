import 'package:flutter/material.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/utils.dart';

Future<bool> chooseDesktopMultiRoomMode(
  BuildContext context,
  AppSettingsController settings,
) async {
  final current = settings.desktopMultiRoomMode.value;
  final selected = await Utils.showDialogSafe<DesktopMultiRoomMode>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('默认多开方式'),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('从关注页多开时使用，可在「多开设置」中修改。'),
            const SizedBox(height: 8),
            for (final mode in DesktopMultiRoomMode.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(mode == DesktopMultiRoomMode.inline
                    ? Icons.grid_view
                    : Icons.filter_none),
                title: Text(mode.label),
                subtitle: Text(mode == DesktopMultiRoomMode.inline
                    ? '在一个窗口内同时观看多个直播间'
                    : '每个直播间单独开窗，自动平铺'),
                trailing: current == mode ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(context).pop(mode),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    ),
  );
  if (selected == null) return false;
  if (selected != current) await settings.setDesktopMultiRoomMode(selected);
  return true;
}
