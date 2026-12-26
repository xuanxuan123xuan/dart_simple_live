import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

class FollowPinManagementPage extends StatelessWidget {
  const FollowPinManagementPage({super.key});

  FollowService get service => FollowService.instance;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PageBar(
        '管理置顶序列',
        actions: [
          BarAction('添加主播', 'plus', () => _showAddDialog(context),
              icon: Icons.add),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text('长按主播卡片拖动排序。仅开播时置顶，移出序列不影响特别关注。'),
            ),
            Expanded(
              child: Obx(() {
                final items = service.pinnedFollowList;
                if (items.isEmpty) {
                  return const Center(child: Text('还没有置顶主播'));
                }
                return ReorderableListView.builder(
                  padding: const EdgeInsets.all(8),
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorderItem: (from, to) =>
                      service.movePinnedFollow(items[from], to - from),
                  itemBuilder: (_, index) =>
                      ReorderableDelayedDragStartListener(
                    key: ValueKey(items[index].id),
                    index: index,
                    enabled: items.length > 1,
                    child: _buildItem(items[index], index),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(FollowUser item, int index) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        horizontalTitleGap: 8,
        minLeadingWidth: 24,
        leading: Text('${index + 1}'),
        title: Text(item.userName.isEmpty ? item.roomId : item.userName,
            maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${item.isSpecialFollow ? "特别关注" : "普通关注"} · '
          '${Sites.allSites[item.siteId]?.name ?? item.siteId}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.drag_handle),
            IconButton(
              tooltip: '移除',
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => service.setPinnedFollow(item, false),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddDialog(BuildContext context) async {
    final candidates = service.followList
        .where((item) => !item.inPinnedSequence)
        .toList(growable: false);
    if (candidates.isEmpty) {
      Get.snackbar('添加置顶主播', '没有可添加的关注主播');
      return;
    }
    final native = await IosPanel.show(
      title: '添加置顶主播',
      items: [
        for (var i = 0; i < candidates.length; i++)
          {
            'id': '$i',
            'label': candidates[i].userName.isEmpty
                ? candidates[i].roomId
                : candidates[i].userName,
            'subtitle':
                '${Sites.allSites[candidates[i].siteId]?.name ?? candidates[i].siteId}'
                    '${candidates[i].isSpecialFollow ? " · 特别关注" : ""}',
          },
      ],
    );
    if (native.handled) {
      final index = int.tryParse(native.action ?? '');
      if (index != null && index >= 0 && index < candidates.length) {
        await service.setPinnedFollow(candidates[index], true);
      }
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加置顶主播'),
        content: SizedBox(
          width: 520,
          height: 520,
          child: ListView.builder(
            itemCount: candidates.length,
            itemBuilder: (_, index) {
              final item = candidates[index];
              return ListTile(
                title:
                    Text(item.userName.isEmpty ? item.roomId : item.userName),
                subtitle: Text(
                  '${Sites.allSites[item.siteId]?.name ?? item.siteId}'
                  '${item.isSpecialFollow ? " · 特别关注" : ""}',
                ),
                trailing: const Icon(Icons.push_pin_outlined),
                onTap: () async {
                  await service.setPinnedFollow(item, true);
                  if (context.mounted) Navigator.of(context).pop();
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
