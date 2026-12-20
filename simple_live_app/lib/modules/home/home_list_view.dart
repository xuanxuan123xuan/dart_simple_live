import 'package:simple_live_app/widgets/xiaohongshu_link_only_notice.dart';
import 'package:flutter/material.dart';

import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_navigation_layout.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_app/widgets/live_room_grid_layout.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/app/constant.dart';

class HomeListView extends StatelessWidget {
  final String tag;
  const HomeListView(this.tag, {Key? key}) : super(key: key);
  HomeListController get controller => Get.find<HomeListController>(tag: tag);
  @override
  Widget build(BuildContext context) {
    // Masonry 自适应高度，mainAxisExtent 仅 useFixedGrid 预留。
    final layout = LiveRoomGridLayout.resolve(
      MediaQuery.sizeOf(context).width,
      // Keep the home cards aligned with the card layout on the follow page.
      // The bottom navigation has a 12 px outer inset, so an 8 px grid inset
      // leaves the same small overlap-free gap on both pages.
      horizontalPadding: 8,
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
            ? XiaohongshuLinkOnlyNotice(
                title: "暂无小红书推荐直播",
                onOpenSearch: _openXiaohongshuSearch,
              )
            : null,
        padding: AppStyle.edgeInsetsH8.copyWith(
          top: 0,
          bottom: IndexedNavigationLayout.listBottom(context),
        ),
        headerSlivers: [
          SliverToBoxAdapter(child: SizedBox(height: topClearance)),
        ],
        // Balance the header so the error is centered in the full viewport.
        errorPadding: EdgeInsets.only(bottom: topClearance),
        refreshHeaderIndex: 1,
        firstRefresh: true,
        errorActionLabel:
            controller.site.id == Constant.kXiaohongshu ? "粘贴直播链接" : null,
        onErrorAction: controller.site.id == Constant.kXiaohongshu
            ? _openXiaohongshuSearch
            : null,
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

  void _openXiaohongshuSearch() {
    Get.toNamed(
      RoutePath.kSearch,
      arguments: const {'siteId': Constant.kXiaohongshu},
    );
  }
}
