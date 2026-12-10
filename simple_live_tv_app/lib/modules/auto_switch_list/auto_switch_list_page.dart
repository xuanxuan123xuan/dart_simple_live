import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/app_focus_node.dart';
import 'package:simple_live_tv_app/app/app_style.dart';
import 'package:simple_live_tv_app/models/auto_switch_item.dart';
import 'package:simple_live_tv_app/services/auto_switch_list_service.dart';
import 'package:simple_live_tv_app/services/db_service.dart';
import 'package:simple_live_tv_app/widgets/app_scaffold.dart';
import 'package:simple_live_tv_app/widgets/button/highlight_button.dart';

class AutoSwitchListPage extends StatelessWidget {
  const AutoSwitchListPage({super.key});

  @override
  Widget build(BuildContext context) {
    final service = AutoSwitchListService.instance;
    return AppScaffold(
      child: Column(
        children: [
          AppStyle.vGap32,
          Row(
            children: [
              AppStyle.hGap48,
              HighlightButton(
                focusNode: AppFocusNode(),
                iconData: Icons.arrow_back,
                text: '返回',
                onTap: Get.back,
              ),
              AppStyle.hGap32,
              Text('轮播列表',
                  style: AppStyle.titleStyleWhite.copyWith(fontSize: 36.w)),
              const Spacer(),
              HighlightButton(
                focusNode: AppFocusNode(),
                iconData: Icons.playlist_add,
                text: '选择关注',
                onTap: () => _selectFollows(context, service),
              ),
              AppStyle.hGap16,
              HighlightButton(
                focusNode: AppFocusNode(),
                iconData: Icons.history,
                text: '从观看记录导入',
                onTap: () => _selectHistory(context, service),
              ),
              AppStyle.hGap16,
              HighlightButton(
                focusNode: AppFocusNode(),
                iconData: Icons.refresh,
                text: '刷新状态',
                onTap: service.refreshStatuses,
              ),
              AppStyle.hGap48,
            ],
          ),
          AppStyle.vGap32,
          Expanded(
            child: Obx(
              () => service.items.isEmpty
                  ? const Center(child: Text('轮播列表为空，可从关注或观看记录加入直播间'))
                  : ListView.builder(
                      padding: AppStyle.edgeInsetsH48,
                      itemCount: service.items.length,
                      itemBuilder: (context, index) {
                        final item = service.items[index];
                        return _AutoSwitchItemTile(
                          key: ValueKey(item.id),
                          item: item,
                          canMoveUp: index > 0,
                          canMoveDown: index < service.items.length - 1,
                          onMoveUp: () => service.move(index, index - 1),
                          onMoveDown: () => service.move(index, index + 2),
                          onRemove: () => service.remove(item.id),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _selectFollows(
  BuildContext context,
  AutoSwitchListService service,
) async {
  final follows = DBService.instance.getFollowList();
  if (follows.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('关注列表为空')),
    );
    return;
  }
  await _selectRooms(
    context,
    service,
    title: '选择要加入轮播列表的关注',
    rooms: follows.map(AutoSwitchItem.fromFollow).toList(),
    selected: service.items.map((item) => item.id).toSet(),
  );
}

Future<void> _selectHistory(
  BuildContext context,
  AutoSwitchListService service,
) async {
  final histories = DBService.instance.getHistores();
  final seen = service.items.map((item) => item.id).toSet();
  final rooms = [
    for (final history in histories)
      if (history.siteId.isNotEmpty &&
          history.roomId.isNotEmpty &&
          seen.add(history.id))
        AutoSwitchItem.fromHistory(history),
  ];
  if (rooms.isEmpty) {
    final message = histories.isEmpty ? '暂无观看记录' : '没有可加入的观看记录';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    return;
  }
  await _selectRooms(context, service,
      title: '从观看记录导入', rooms: rooms, selected: {});
}

Future<void> _selectRooms(
  BuildContext context,
  AutoSwitchListService service, {
  required String title,
  required List<AutoSwitchItem> rooms,
  required Set<String> selected,
}) async {
  final result = await showDialog<Set<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 720,
          height: 520,
          child: ListView.builder(
            itemCount: rooms.length,
            itemBuilder: (context, index) {
              final room = rooms[index];
              return CheckboxListTile(
                autofocus: index == 0,
                value: selected.contains(room.id),
                title: Text(
                  room.userName.isEmpty ? room.roomId : room.userName,
                ),
                subtitle: Text('${room.siteId} · ${room.roomId}'),
                onChanged: (checked) {
                  setState(() {
                    if (checked == true) {
                      selected.add(room.id);
                    } else {
                      selected.remove(room.id);
                    }
                  });
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              if (rooms.every((room) => selected.contains(room.id))) {
                selected.clear();
              } else {
                selected.addAll(rooms.map((room) => room.id));
              }
            }),
            child: Text(rooms.every((room) => selected.contains(room.id))
                ? '取消全选'
                : '全选'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.of(context).pop(selected),
            child: const Text('加入'),
          ),
        ],
      ),
    ),
  );
  if (result == null) return;
  await service.addItems(rooms.where((room) => result.contains(room.id)));
}

class _AutoSwitchItemTile extends StatelessWidget {
  const _AutoSwitchItemTile({
    required this.item,
    required this.onRemove,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onMoveUp,
    required this.onMoveDown,
    super.key,
  });

  final AutoSwitchItem item;
  final VoidCallback onRemove;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: item.face.isEmpty
            ? const Icon(Icons.person)
            : CircleAvatar(backgroundImage: NetworkImage(item.face)),
        title: Text(item.userName.isEmpty ? item.roomId : item.userName),
        subtitle: Text('${item.siteId} · ${_statusLabel(item.liveStatus)}'),
        trailing: Wrap(
          spacing: 4,
          children: [
            IconButton(
              tooltip: '上移',
              icon: const Icon(Icons.arrow_upward),
              onPressed: canMoveUp ? onMoveUp : null,
            ),
            IconButton(
              tooltip: '下移',
              icon: const Icon(Icons.arrow_downward),
              onPressed: canMoveDown ? onMoveDown : null,
            ),
            IconButton(
              tooltip: '移除',
              icon: const Icon(Icons.delete_outline),
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(int status) {
    return switch (status) {
      2 => '直播中',
      1 => '未开播',
      _ => '未确认',
    };
  }
}
