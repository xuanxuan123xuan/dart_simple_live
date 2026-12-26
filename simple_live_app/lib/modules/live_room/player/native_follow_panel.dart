import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

/// Returns false when the richer Flutter follow panel should be opened.
Future<bool> showNativeFollowPanel(LiveRoomController controller) async {
  if (!IosPanel.available) return false;
  final room = '${controller.site.id}/${controller.roomId}';
  var mode = controller.liveRoomFollowFilterMode.value.clamp(0, 3);
  String? selectedTag;
  final labels = ['全部', '直播中', '未开播', '未知'];
  String getKind() => controller.useBottomSheetPlayerMenus ? 'sheet' : 'side';
  String getTag() =>
      controller.useBottomSheetPlayerMenus ? 'playerSheet' : 'playerSide';
  bool currentRoom() =>
      !controller.isClosed &&
      room == '${controller.site.id}/${controller.roomId}';
  while (IosPanel.available && currentRoom()) {
    final service = FollowService.instance;
    final source = switch (mode) {
      1 => service.liveList,
      2 => service.notLiveList,
      3 => service.unknownList,
      _ => service.followList,
    };
    final users = service
        .sortFollowUsers(source)
        .where((user) =>
            selectedTag == null || user.tagNames.contains(selectedTag))
        .toList();
    final tags = service.followTagList.toList();
    final result = await IosPanel.show(
      title: '关注列表',
      kind: getKind(),
      tag: getTag(),
      items: [
        {'id': 'filter', 'label': '状态筛选', 'subtitle': labels[mode]},
        if (tags.isNotEmpty)
          {'id': 'tag', 'label': '标签筛选', 'subtitle': selectedTag ?? '全部标签'},
        {'id': 'advanced', 'label': '更多筛选与长按预览'},
        if (users.isEmpty)
          {'id': 'empty', 'label': '当前筛选下暂无主播', 'kind': 'info'},
        for (var i = 0; i < users.length; i++)
          {
            'id': 'user:$i',
            'label': users[i].userName,
            'subtitle': users[i].liveStatus.value == 2
                ? '直播中'
                : users[i].liveStatus.value == 1
                    ? '未开播'
                    : '状态未知',
            'selected': users[i].siteId == controller.site.id &&
                users[i].roomId == controller.roomId
          },
      ],
    );
    if (!result.handled) return false;
    if (!currentRoom() || result.action == null) return true;
    final action = result.action!;
    if (action == 'advanced') return false;
    if (action == 'filter') {
      final choice = await IosPanel.show(
          title: '状态筛选',
          kind: getKind(),
          tag: getTag(),
          items: [
            for (var i = 0; i < labels.length; i++)
              {'id': '$i', 'label': labels[i], 'selected': mode == i},
          ]);
      if (!choice.handled) return false;
      final chosen = int.tryParse(choice.action ?? '');
      if (chosen != null && chosen >= 0 && chosen < labels.length) {
        mode = chosen;
        controller.liveRoomFollowFilterMode.value = mode;
      }
    } else if (action == 'tag') {
      final choice = await IosPanel.show(
          title: '标签筛选',
          kind: getKind(),
          tag: getTag(),
          items: [
            {'id': '-1', 'label': '全部标签', 'selected': selectedTag == null},
            for (var i = 0; i < tags.length; i++)
              {
                'id': '$i',
                'label': tags[i].tag,
                'selected': selectedTag == tags[i].tag
              },
          ]);
      if (!choice.handled) return false;
      final chosen = int.tryParse(choice.action ?? '');
      if (chosen == -1) selectedTag = null;
      if (chosen != null && chosen >= 0 && chosen < tags.length) {
        selectedTag = tags[chosen].tag;
      }
    } else if (action.startsWith('user:')) {
      final index = int.tryParse(action.substring(5));
      if (index != null && index >= 0 && index < users.length) {
        final user = users[index];
        final site = Sites.allSites[user.siteId];
        if (site != null &&
            (user.siteId != controller.site.id ||
                user.roomId != controller.roomId)) {
          await controller.resetRoom(site, user.roomId);
        }
      }
      return true;
    }
  }
  return true;
}
