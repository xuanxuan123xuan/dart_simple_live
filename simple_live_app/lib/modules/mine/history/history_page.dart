import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/glass/glass_popup_menu.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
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
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PageBar(
        "观看记录",
        actions: [
          BarAction('清空', 'trash', controller.clean,
              icon: Icons.delete_outline, showLabel: true),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Row(children: [
            Expanded(
                child: IosSearchInput(
              placeholder: '搜索主播、房间号或平台',
              initialText: controller.search.value,
              onChanged: (value) {
                controller.search.value = value;
                controller.applyFilters();
              },
            )),
            Obx(() => IosGlassButton(
                  action: IosAction('排序', 'line.3.horizontal.decrease', null,
                      selected: controller.sort.value != HistorySort.time,
                      children: [
                        for (final order in HistorySort.values)
                          IosAction(
                              switch (order) {
                                HistorySort.time => '按时间',
                                HistorySort.name => '按名称',
                                HistorySort.platform => '按平台',
                              },
                              '', () {
                            controller.sort.value = order;
                            controller.applyFilters();
                          }, selected: order == controller.sort.value),
                      ]),
                  fallback: Obx(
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
                )),
            Obx(() {
              final active = controller.selecting.value;
              final title = active ? '取消' : '多选';
              void toggle() {
                controller.selecting.toggle();
                controller.selected.clear();
              }

              return IosGlassButton(
                width: 68,
                action: IosAction(title, '', toggle, showLabel: true),
                fallback: TextButton(onPressed: toggle, child: Text(title)),
              );
            }),
          ]),
        ),
        Obx(() {
          if (!controller.selecting.value) return const SizedBox.shrink();
          final count = controller.selected.length;
          return IosActionBar(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            actions: [
              IosAction('全选当前结果', 'checkmark.circle', controller.selectVisible,
                  showLabel: true),
              IosAction(
                  '反选', 'arrow.left.arrow.right', controller.invertVisible,
                  showLabel: true),
              IosAction('删除 ($count)', 'trash',
                  count == 0 ? null : controller.deleteSelected,
                  showLabel: true),
            ],
            fallback: Wrap(children: [
              TextButton(
                  onPressed: controller.selectVisible,
                  child: const Text('全选当前结果')),
              TextButton(
                  onPressed: controller.invertVisible, child: const Text('反选')),
              TextButton(
                  onPressed: controller.deleteSelected,
                  child: Text('删除 ($count)')),
            ]),
          );
        }),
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
