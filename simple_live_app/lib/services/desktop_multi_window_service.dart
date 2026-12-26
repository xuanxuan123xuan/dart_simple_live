import 'dart:io';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/desktop_startup_args.dart';
import 'package:simple_live_app/app/desktop_window_bounds.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:window_manager/window_manager.dart';

class DesktopMultiWindowService {
  const DesktopMultiWindowService._();

  static final Set<int> _openedProcessIds = <int>{};

  static bool supportsPlatform(String platform) =>
      platform == 'windows' || platform == 'macos';

  static bool get isSupported => supportsPlatform(Platform.operatingSystem);

  static bool get hasOpenedRooms => _openedProcessIds.isNotEmpty;

  static Future<bool> openRooms(List<MultiRoomItem> rooms) async {
    if (!isSupported || rooms.length < 2) {
      return false;
    }
    final executable = Platform.resolvedExecutable;
    final Display display;
    try {
      final displays = await screenRetriever.getAllDisplays();
      display = displayForWindow(
            displays,
            await windowManager.getBounds(),
            windowsPixelRatio:
                Platform.isWindows ? windowManager.getDevicePixelRatio() : null,
          ) ??
          await screenRetriever.getPrimaryDisplay();
    } catch (error, stack) {
      Log.e('读取多开窗口工作区失败：$error', stack);
      SmartDialog.showToast("无法获取屏幕尺寸，本次改为同屏播放");
      return false;
    }
    final gap = AppSettingsController.instance.effectiveMultiRoomGap;
    final bounds = desktopRoomGrid(displayWorkArea(display), rooms.length, gap);
    if (bounds.isEmpty) {
      SmartDialog.showToast("屏幕放不下 ${rooms.length} 个独立窗口，本次改为同屏播放");
      return false;
    }
    for (var i = 0; i < rooms.length; i += 1) {
      final room = rooms[i];
      final rect = bounds[i];
      final args = [
        DesktopStartupArgs.secondaryInstanceArg,
        DesktopStartupArgs.openSiteArg,
        room.site.id,
        DesktopStartupArgs.openRoomArg,
        room.roomId,
        DesktopStartupArgs.windowLeftArg,
        rect.left.round().toString(),
        DesktopStartupArgs.windowTopArg,
        rect.top.round().toString(),
        DesktopStartupArgs.windowWidthArg,
        rect.width.round().toString(),
        DesktopStartupArgs.windowHeightArg,
        rect.height.round().toString(),
        if (Platform.isWindows && display.scaleFactor != null) ...[
          DesktopStartupArgs.windowScaleArg,
          display.scaleFactor.toString(),
        ],
      ];
      if (AppSettingsController.instance.multiRoomCollapseChat.value) {
        args.add(DesktopStartupArgs.collapseChatArg);
      }
      if (gap == 0) {
        args.add(DesktopStartupArgs.framelessTileArg);
      }
      final process = await Process.start(
        executable,
        args,
        mode: ProcessStartMode.detached,
      );
      _openedProcessIds.add(process.pid);
    }
    SmartDialog.showToast("已打开 ${rooms.length} 个独立直播窗口");
    return true;
  }

  static Future<void> closeOpenedRooms() async {
    if (!isSupported || _openedProcessIds.isEmpty) {
      SmartDialog.showToast("当前没有可关闭的多开窗口");
      return;
    }
    var closed = 0;
    final ids = List<int>.from(_openedProcessIds);
    for (final pid in ids) {
      try {
        final result = Process.killPid(pid);
        if (result) {
          closed += 1;
        }
      } catch (_) {
        // Process may already be closed.
      } finally {
        _openedProcessIds.remove(pid);
      }
    }
    SmartDialog.showToast(
      closed > 0 ? "已关闭 $closed 个多开窗口" : "多开窗口已全部关闭",
    );
  }
}
