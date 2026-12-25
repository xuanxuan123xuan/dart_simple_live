import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/glass/glass_popup_menu.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class HistoryPage extends GetView<HistoryController> {
  const HistoryPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    var rowCount = isDesktop ? 1 : MediaQuery.of(context).size.width ~/ 500;
    if (rowCount < 1) {
      rowCount = 1;
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text("观看记录"),
        actions: [
          TextButton.icon(
            onPressed: controller.clean,
            icon: const Icon(Icons.delete_outline),
            label: const Text("清空"),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Row(children: [
            Expanded(
                child: TextField(
              decoration: const InputDecoration(
                  labelText: '搜索主播、房间号或平台', prefixIcon: Icon(Icons.search)),
              onChanged: (value) {
                controller.search.value = value;
                controller.applyFilters();
              },
            )),
            Obx(
              () => GlassPopupMenu<HistorySort>(
                tooltip: '排序',
                selectedValue: controller.sort.value,
                icon: Icon(
                  Icons.sort,
                  color: controller.sort.value == HistorySort.time
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : Theme.of(context).colorScheme.primary,
                ),
                items: const [
                  GlassPopupMenuItem(HistorySort.time, '按时间',
                      icon: Icons.schedule),
                  GlassPopupMenuItem(HistorySort.name, '按名称',
                      icon: Icons.sort_by_alpha),
                  GlassPopupMenuItem(HistorySort.platform, '按平台',
                      icon: Icons.grid_view_rounded),
                ],
                onSelected: (value) {
                  controller.sort.value = value;
                  controller.applyFilters();
                },
              ),
            ),
            Obx(() => TextButton(
                onPressed: () {
                  controller.selecting.toggle();
                  controller.selected.clear();
                },
                child: Text(controller.selecting.value ? '取消' : '多选'))),
          ]),
        ),
        Obx(() => controller.selecting.value
            ? Wrap(children: [
                TextButton(
                    onPressed: controller.selectVisible,
                    child: const Text('全选当前结果')),
                TextButton(
                    onPressed: controller.invertVisible,
                    child: const Text('反选')),
                TextButton(
                    onPressed: controller.deleteSelected,
                    child: Text('删除 (${controller.selected.length})')),
              ])
            : const SizedBox.shrink()),
        Expanded(
            child: PageGridView(
          padding: AppStyle.pagePadding(),
          crossAxisSpacing: 12,
          crossAxisCount: rowCount,
          pageController: controller,
          firstRefresh: true,
          itemBuilder: (_, i) {
            var item = controller.list[i];
            var site = Sites.allSites[item.siteId]!;
            return Dismissible(
              key: ValueKey(item.id),
              direction: DismissDirection.endToStart,
              background: Container(
                color: Colors.red,
                padding: AppStyle.edgeInsetsA12,
                alignment: Alignment.centerRight,
                child: const Icon(
                  Icons.delete,
                  color: Colors.white,
                ),
              ),
              confirmDismiss: (direction) async {
                if (controller.selecting.value) return false;
                return await Utils.showAlertDialog("确定要删除此记录吗?", title: "删除记录");
              },
              onDismissed: (_) {
                controller.removeItem(item);
              },
              child: Obx(() => ListTile(
                    trailing: controller.selecting.value
                        ? Checkbox(
                            value: controller.selected.contains(item.id),
                            onChanged: (_) =>
                                controller.toggleSelection(item.id))
                        : null,
                    leading: NetImage(
                      item.face,
                      width: 48,
                      height: 48,
                      borderRadius: 24,
                    ),
                    title: Text(item.userName),
                    subtitle: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Image.asset(
                                site.logo,
                                width: 20,
                              ),
                              AppStyle.hGap4,
                              Text(
                                site.name,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          Utils.parseTime(item.updateTime),
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                    onTap: () {
                      if (controller.selecting.value) {
                        controller.toggleSelection(item.id);
                        return;
                      }
                      final onRoomSelected = controller.onRoomSelected;
                      if (onRoomSelected != null) {
                        Get.back();
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          onRoomSelected(site, item.roomId);
                        });
                        return;
                      }
                      AppNavigator.toLiveRoomDetail(
                        site: site,
                        roomId: item.roomId,
                        xiaohongshuHostId: item.xiaohongshuHostId,
                      );
                    },
                    onLongPress: () async {
                      if (controller.selecting.value) {
                        controller.toggleSelection(item.id);
                        return;
                      }
                      var result = await Utils.showAlertDialog("确定要删除此记录吗?",
                          title: "删除记录");
                      if (!result) {
                        return;
                      }
                      controller.removeItem(item);
                    },
                  )),
            );
          },
        )),
      ]),
    );
  }
}
