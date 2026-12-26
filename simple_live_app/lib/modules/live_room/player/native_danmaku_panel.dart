import 'package:get/get.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';

/// Returns false when the live room should open its Flutter settings panel.
Future<bool> showNativeDanmakuPanel(LiveRoomController room) async {
  final context = Get.context;
  if (context == null || !IosNativeList.available) return false;
  if (room.isClosed) return true;
  final site = room.site.id;
  final roomId = room.roomId;
  final side = !room.useBottomSheetPlayerMenus;
  await IosListPanel.show<void>(
    context,
    side: side,
    tag: side ? 'playerSide' : 'playerSheet',
    width: 400,
    heightFactor: .85,
    child: NativeDanmuSettingsView(
      inPanel: true,
      view: DanmuSettingsView(
        siteId: site,
        previewViewportHeight: room.danmakuViewportHeight.value,
        onTapDanmuShield: room.showDanmuShield,
      ),
      livePreview: () => room.danmakuController,
      isActive: () =>
          !room.isClosed && room.site.id == site && room.roomId == roomId,
    ),
  );
  return true;
}
