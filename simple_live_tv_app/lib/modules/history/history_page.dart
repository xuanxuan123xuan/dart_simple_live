import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/app_focus_node.dart';
import 'package:simple_live_tv_app/app/app_style.dart';
import 'package:simple_live_tv_app/modules/history/history_controller.dart';
import 'package:simple_live_tv_app/modules/live_room/live_room_channel.dart';
import 'package:simple_live_tv_app/widgets/app_scaffold.dart';
import 'package:simple_live_tv_app/widgets/button/highlight_button.dart';
import 'package:simple_live_tv_app/widgets/card/anchor_card.dart';

class HistoryPage extends GetView<HistoryController> {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      child: Column(
        children: [
          AppStyle.vGap32,
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AppStyle.hGap48,
              HighlightButton(
                focusNode: AppFocusNode(),
                iconData: Icons.arrow_back,
                text: "返回",
                autofocus: true,
                onTap: () {
                  Get.back();
                },
              ),
              AppStyle.hGap32,
              Text(
                "观看记录",
                style: AppStyle.titleStyleWhite.copyWith(
                  fontSize: 36.w,
                  fontWeight: FontWeight.bold,
                ),
              ),
              AppStyle.hGap24,
              const Spacer(),
              HighlightButton(
                focusNode: AppFocusNode(),
                iconData: Icons.delete_outline_rounded,
                text: "清空",
                onTap: () {
                  controller.clean();
                },
              ),
              AppStyle.hGap48,
            ],
          ),
          AppStyle.vGap24,
          Obx(() => Wrap(spacing: 12, children: [
                HighlightButton(
                    focusNode: AppFocusNode(),
                    text: '搜索',
                    iconData: Icons.search,
                    onTap: () async {
                      final field =
                          TextEditingController(text: controller.search.value);
                      final result = await showDialog<String>(
                          context: context,
                          builder: (context) => AlertDialog(
                                title: const Text('搜索主播、房间号或平台'),
                                content: TextField(
                                    controller: field,
                                    autofocus: true,
                                    onSubmitted: (value) =>
                                        Navigator.pop(context, value)),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('取消')),
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(context, field.text),
                                      child: const Text('搜索'))
                                ],
                              ));
                      if (result != null) {
                        controller.search.value = result;
                        controller.applyFilters();
                      }
                    }),
                HighlightButton(
                    focusNode: AppFocusNode(),
                    text: '排序：${switch (controller.sort.value) {
                      HistorySort.time => '时间',
                      HistorySort.name => '名称',
                      HistorySort.platform => '平台'
                    }}',
                    iconData: Icons.sort,
                    onTap: () {
                      controller.sort.value = HistorySort.values[
                          (controller.sort.value.index + 1) %
                              HistorySort.values.length];
                      controller.applyFilters();
                    }),
                HighlightButton(
                    focusNode: AppFocusNode(),
                    text: controller.selecting.value ? '退出多选' : '多选',
                    iconData: Icons.checklist,
                    onTap: () {
                      controller.selecting.toggle();
                      controller.selected.clear();
                    }),
                if (controller.selecting.value) ...[
                  HighlightButton(
                      focusNode: AppFocusNode(),
                      text: '全选',
                      iconData: Icons.select_all,
                      onTap: controller.selectAll),
                  HighlightButton(
                      focusNode: AppFocusNode(),
                      text: '反选',
                      iconData: Icons.flip,
                      onTap: controller.invert),
                  HighlightButton(
                      focusNode: AppFocusNode(),
                      text: '删除 ${controller.selected.length}',
                      iconData: Icons.delete,
                      onTap: controller.deleteSelected),
                ],
              ])),
          AppStyle.vGap24,
          Expanded(
            child: Obx(
              () => MasonryGridView.count(
                padding: AppStyle.edgeInsetsH48,
                itemCount: controller.list.length,
                crossAxisCount: 3,
                crossAxisSpacing: 48.w,
                mainAxisSpacing: 40.w,
                shrinkWrap: true,
                physics: const AlwaysScrollableScrollPhysics(),
                itemBuilder: (_, i) {
                  var item = controller.list[i];
                  final channels = controller.list
                      .map((entry) => LiveRoomChannel(
                            siteId: entry.siteId,
                            roomId: entry.roomId,
                          ))
                      .toList(growable: false);
                  return AnchorCard(
                    face: item.face,
                    name: item.userName,
                    siteId: item.siteId,
                    liveStatus: 0,
                    roomId: item.roomId,
                    channels: channels,
                    playing: controller.selected.contains(item.id),
                    onTap: controller.selecting.value
                        ? () => controller.toggle(item.id)
                        : null,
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
