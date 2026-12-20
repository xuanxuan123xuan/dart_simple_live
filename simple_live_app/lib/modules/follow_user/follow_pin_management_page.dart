import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/services/follow_service.dart';

class FollowPinManagementPage extends StatelessWidget {
  const FollowPinManagementPage({super.key});

  FollowService get service => FollowService.instance;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('管理置顶序列'),
        actions: [
          IconButton(
            tooltip: '添加主播',
            icon: const Icon(Icons.add),
            onPressed: () => _showAddDialog(context),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text('仅开播时按序置顶，移出序列不影响特别关注。'),
            ),
            Expanded(
              child: Obx(() {
                final items = service.pinnedFollowList;
                if (items.isEmpty) {
                  return const Center(child: Text('还没有置顶主播'));
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(8),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, index) =>
                      _buildItem(items[index], index, items.length),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(FollowUser item, int index, int count) {
    return Card(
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
        trailing: Wrap(
          spacing: 2,
          children: [
            IconButton(
              tooltip: '上移',
              icon: const Icon(Icons.arrow_upward),
              onPressed:
                  index == 0 ? null : () => service.movePinnedFollow(item, -1),
            ),
            IconButton(
              tooltip: '下移',
              icon: const Icon(Icons.arrow_downward),
              onPressed: index == count - 1
                  ? null
                  : () => service.movePinnedFollow(item, 1),
            ),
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
