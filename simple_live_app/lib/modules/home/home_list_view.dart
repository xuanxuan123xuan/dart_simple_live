import 'package:simple_live_app/widgets/xiaohongshu_link_only_notice.dart';
import 'package:flutter/material.dart';

import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_app/widgets/live_room_grid_layout.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class HomeListView extends StatelessWidget {
  final String tag;
  const HomeListView(this.tag, {Key? key}) : super(key: key);
  HomeListController get controller => Get.find<HomeListController>(tag: tag);
  @override
  Widget build(BuildContext context) {
    // Masonry 自适应高度，mainAxisExtent 仅 useFixedGrid 预留。
    final layout = LiveRoomGridLayout.resolve(
      MediaQuery.sizeOf(context).width,
      detailsExtent: 0,
    );
    // The body already extends behind the transparent app bar. Reserve only
    // the status-bar inset and a small breathing space; adding kToolbarHeight
    // here double-counts the floating selector and leaves a large blank band.
    final topClearance = MediaQuery.paddingOf(context).top + 8;
    return KeepAliveWrapper(
      child: PageGridView(
        pageController: controller,
        emptyWidget: controller.site.id == Constant.kXiaohongshu
            ? const XiaohongshuLinkOnlyNotice()
            : null,
        padding: AppStyle.edgeInsetsA12.copyWith(
          top: 0,
          bottom: 96,
        ),
        headerSlivers: [
          SliverToBoxAdapter(child: SizedBox(height: topClearance)),
        ],
        refreshHeaderIndex: 1,
        firstRefresh: true,
        mainAxisSpacing: LiveRoomGridLayout.defaultSpacing,
        crossAxisSpacing: LiveRoomGridLayout.defaultSpacing,
        crossAxisCount: layout.crossAxisCount,
        itemBuilder: (_, i) {
          var item = controller.list[i];
          return LiveRoomCard(controller.site, item);
        },
      ),
    );
  }
}
