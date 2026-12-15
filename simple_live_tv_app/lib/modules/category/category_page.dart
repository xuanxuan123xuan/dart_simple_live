import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:simple_live_core/simple_live_core.dart'
    show XiaohongshuCategoryIcon;
import 'package:simple_live_tv_app/routes/app_navigation.dart';
import 'package:simple_live_tv_app/widgets/highlight_widget.dart';
import 'package:simple_live_tv_app/widgets/net_image.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/app_focus_node.dart';
import 'package:simple_live_tv_app/app/app_style.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/widgets/tv_xiaohongshu_link_notice.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/modules/category/category_controller.dart';
import 'package:simple_live_tv_app/widgets/app_scaffold.dart';
import 'package:simple_live_tv_app/widgets/button/highlight_button.dart';
import 'package:simple_live_tv_app/widgets/status/app_empty_widget.dart';
import 'package:simple_live_tv_app/widgets/status/app_error_widget.dart';

class CategoryPage extends GetView<CategoryController> {
  const CategoryPage({super.key});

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
                "直播类目",
                style: AppStyle.titleStyleWhite.copyWith(
                  fontSize: 36.w,
                  fontWeight: FontWeight.bold,
                ),
              ),
              AppStyle.hGap24,
              const Spacer(),
              Obx(
                () => Visibility(
                  visible: controller.loadding.value,
                  child: SizedBox(
                    width: 48.w,
                    height: 48.w,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 4.w,
                    ),
                  ),
                ),
              ),
              AppStyle.hGap24,
              Obx(() => controller.siteId.value == Constant.kXiaohongshu
                  ? HighlightButton(
                      focusNode: AppFocusNode(),
                      iconData: Icons.refresh,
                      text: "刷新",
                      onTap: controller.refreshData,
                    )
                  : const SizedBox.shrink()),
              AppStyle.hGap48,
            ],
          ),
          AppStyle.vGap24,
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 36.w,
            children: Sites.supportSites
                .map(
                  (e) => Obx(
                    () => HighlightButton(
                      icon: Image.asset(
                        e.logo,
                        width: 48.w,
                        height: 48.w,
                      ),
                      text: e.name,
                      selected: controller.siteId.value == e.id,
                      focusNode: AppFocusNode(),
                      onTap: () {
                        controller.setSite(e.id);
                      },
                    ),
                  ),
                )
                .toList(),
          ),
          AppStyle.vGap24,
          Expanded(
            child: Obx(
              () {
                if (controller.pageError.value) {
                  return controller.siteId.value == Constant.kXiaohongshu
                      ? TvXiaohongshuLinkNotice(
                          title: "小红书分类加载失败",
                          errorMessage: controller.errorMsg.value,
                          onRetry: controller.loadData,
                        )
                      : AppErrorWidget(
                          errorMsg: controller.errorMsg.value,
                          onRefresh: controller.loadData,
                        );
                }
                if (controller.pageEmpty.value) {
                  return AppEmptyWidget(
                    text: controller.siteId.value == Constant.kXiaohongshu
                        ? "暂无小红书直播分类"
                        : null,
                    onRefresh: controller.refreshData,
                  );
                }
                return ListView.builder(
                  padding: AppStyle.edgeInsetsH48,
                  itemCount: controller.list.length,
                  controller: controller.scrollController,
                  itemBuilder: (_, i) {
                    var item = controller.list[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (controller.siteId.value != Constant.kXiaohongshu)
                          Padding(
                            padding: AppStyle.edgeInsetsV32,
                            child: Text(
                              item.name,
                              style: AppStyle.titleStyleWhite,
                            ),
                          ),
                        Obx(
                          () => GridView.count(
                            shrinkWrap: true,
                            padding: AppStyle.edgeInsetsV8,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisCount: 8,
                            crossAxisSpacing: 36.w,
                            mainAxisSpacing: 36.w,
                            children: item.showAll.value
                                ? (item.childrenExt
                                    .map(
                                      (e) => buildSubCategory(e),
                                    )
                                    .toList())
                                : (item.take15
                                    .map(
                                      (e) => buildSubCategory(e),
                                    )
                                    .toList()
                                  ..add(buildShowMore(item))),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  IconData _xiaohongshuIcon(String name) =>
      switch (XiaohongshuCategoryIcon.forName(name)) {
        XiaohongshuCategoryIcon.grid => Icons.grid_view_rounded,
        XiaohongshuCategoryIcon.game => Icons.sports_esports_rounded,
        XiaohongshuCategoryIcon.music => Icons.music_note_rounded,
        XiaohongshuCategoryIcon.talent => Icons.auto_awesome_rounded,
        XiaohongshuCategoryIcon.chat => Icons.forum_rounded,
        XiaohongshuCategoryIcon.food => Icons.restaurant_rounded,
        XiaohongshuCategoryIcon.life => Icons.park_rounded,
        XiaohongshuCategoryIcon.craft => Icons.palette_rounded,
        XiaohongshuCategoryIcon.sports => Icons.sports_basketball_rounded,
        XiaohongshuCategoryIcon.car => Icons.directions_car_rounded,
        XiaohongshuCategoryIcon.education => Icons.school_rounded,
        XiaohongshuCategoryIcon.anime => Icons.face_retouching_natural_rounded,
        XiaohongshuCategoryIcon.finance => Icons.trending_up_rounded,
        XiaohongshuCategoryIcon.tech => Icons.memory_rounded,
        XiaohongshuCategoryIcon.film => Icons.movie_rounded,
        XiaohongshuCategoryIcon.shopping => Icons.shopping_bag_rounded,
        XiaohongshuCategoryIcon.pets => Icons.pets_rounded,
      };

  Widget buildSubCategory(LiveSubCategoryExt item) {
    final fallback = item.site.id == Constant.kXiaohongshu
        ? SizedBox.square(
            dimension: 64.w,
            child: Icon(_xiaohongshuIcon(item.name),
                size: 48.w,
                color: item.focusNode.isFoucsed.value
                    ? Colors.black
                    : Colors.white),
          )
        : null;
    return HighlightWidget(
      focusNode: item.focusNode,
      onTap: () {
        AppNavigator.toCategoryDetail(site: item.site, category: item);
      },
      color: Colors.white10,
      borderRadius: AppStyle.radius16,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          (item.pic != null && item.pic!.isNotEmpty)
              ? NetImage(
                  item.pic ?? "",
                  width: 64.w,
                  height: 64.w,
                  borderRadius: 16.w,
                  cacheWidth: 100,
                  errorWidget: fallback,
                )
              : fallback ??
                  Image.asset(
                    "assets/images/${item.site.id}.png",
                    width: 64.w,
                    height: 64.w,
                  ),
          AppStyle.vGap12,
          Text(
            item.name,
            maxLines: 1,
            textAlign: TextAlign.center,
            style: item.focusNode.isFoucsed.value
                ? AppStyle.textStyleBlack
                : AppStyle.textStyleWhite,
          ),
        ],
      ),
    );
  }

  Widget buildShowMore(AppLiveCategory item) {
    return HighlightWidget(
      focusNode: item.moreFocusNode,
      onTap: () {
        item.showAll.value = true;
      },
      color: Colors.white10,
      borderRadius: AppStyle.radius16,
      child: Center(
        child: Text(
          "显示全部",
          maxLines: 1,
          textAlign: TextAlign.center,
          style: item.moreFocusNode.isFoucsed.value
              ? AppStyle.textStyleBlack
              : AppStyle.textStyleWhite,
        ),
      ),
    );
  }
}
