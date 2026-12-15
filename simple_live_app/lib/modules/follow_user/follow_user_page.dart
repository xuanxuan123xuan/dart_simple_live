import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/sync/profile_backup/profile_backup_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/current_room_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/filter_button.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class FollowUserPage extends StatefulWidget {
  const FollowUserPage({Key? key}) : super(key: key);

  @override
  State<FollowUserPage> createState() => _FollowUserPageState();
}

class _FollowUserPageState extends State<FollowUserPage> {
  @override
  Widget build(BuildContext context) {
    final controller = Get.find<FollowUserController>();
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        forceMaterialTransparency: true,
        actionsPadding: const EdgeInsets.only(right: 8),
        flexibleSpace: const SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: GlassSurface(
              role: GlassSurfaceRole.navigation,
              radius: 22,
              liveBackdrop: true,
              child: SizedBox.expand(),
            ),
          ),
        ),
        title: const Text("关注用户"),
        actions: [
          IconButton(
            tooltip: "搜索主播",
            onPressed: () => _showSearchDialog(context, controller),
            icon: Obx(
              () => Icon(
                controller.searchKeyword.value.isEmpty
                    ? Icons.search
                    : Icons.manage_search,
              ),
            ),
          ),
          IconButton(
            tooltip: "显示与筛选",
            onPressed: () => _showDisplaySheet(context, controller),
            icon: const Icon(Icons.tune),
          ),
          Obx(
            () => Visibility(
              visible: controller.paginationEnabled.value &&
                  !PlatformUtils.isMobileApp,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: "上一页",
                    onPressed: controller.currentDisplayPage.value > 1
                        ? controller.goToPreviousPage
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text(
                    "${controller.currentDisplayPage.value}/${controller.totalDisplayPages.value}",
                  ),
                  IconButton(
                    tooltip: "下一页",
                    onPressed: controller.currentDisplayPage.value <
                            controller.totalDisplayPages.value
                        ? controller.goToNextPage
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                  IconButton(
                    tooltip: "刷新当前页",
                    onPressed: controller.refreshCurrentPageStatus,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: "刷新全部",
                    onPressed: controller.refreshAllStatus,
                    icon: const Icon(Icons.sync),
                  ),
                ],
              ),
            ),
          ),
          if (PlatformUtils.supportsInlineMultiRoomOf(context)) ...[
            Obx(
              () => TextButton.icon(
                onPressed: controller.multiSelectMode.value
                    ? controller.openSelectedMultiRooms
                    : controller.toggleMultiSelectMode,
                icon: Icon(
                  controller.multiSelectMode.value
                      ? Icons.grid_view
                      : Icons.grid_view_outlined,
                ),
                label: Text(
                  controller.multiSelectMode.value
                      ? "开始同屏(${controller.selectedMultiRoomKeys.length})"
                      : "多开同屏",
                ),
              ),
            ),
            Obx(
              () => Visibility(
                visible: controller.multiSelectMode.value,
                child: IconButton(
                  tooltip: "取消多选",
                  onPressed: controller.toggleMultiSelectMode,
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ],
          Obx(
            () {
              final glassEnabled =
                  AppSettingsController.instance.glassMode.value !=
                      AppGlassMode.off;
              final theme = Theme.of(context);
              return PopupMenuButton<String>(
                tooltip: "更多",
                color: glassEnabled
                    ? theme.popupMenuTheme.color
                    : theme.colorScheme.surfaceContainerHigh,
                surfaceTintColor: Colors.transparent,
                onSelected: (value) {
                  switch (value) {
                    case "data":
                      Get.toNamed(
                        RoutePath.kProfileBackup,
                        arguments: ProfileBackupController.kFollowDataArgument,
                      );
                      break;
                    case "tags":
                      showTagsManager(controller);
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: "data",
                    child: Row(
                      children: [
                        Icon(Remix.file_transfer_line),
                        SizedBox(width: 12),
                        Text("数据管理"),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: "tags",
                    child: Row(
                      children: [
                        Icon(Remix.price_tag_line),
                        SizedBox(width: 12),
                        Text("标签管理"),
                      ],
                    ),
                  ),
                ],
                icon: const Icon(Icons.more_vert),
              );
            },
          ),
        ],
        leading: Obx(
          () => Padding(
            padding: const EdgeInsets.only(left: 8),
            child: FollowService.instance.updating.value
                ? const IconButton(
                    onPressed: null,
                    icon: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    onPressed: () {
                      controller.refreshData();
                    },
                    icon: const Icon(Icons.refresh),
                  ),
          ),
        ),
      ),
      body: Stack(
        children: [
          Obx(
            () {
              // Establish the dependency for the selected multi-room count.
              controller.selectedMultiRoomCount.value;
              final layout = _resolveLayoutSpec(context, controller);
              const gridPadding = EdgeInsets.only(
                left: 8,
                right: 8,
                bottom: 96,
              );
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragEnd: (details) {
                  if (!controller.paginationEnabled.value) {
                    return;
                  }
                  final velocity = details.primaryVelocity ?? 0;
                  if (velocity < -260) {
                    controller.goToNextPage();
                  } else if (velocity > 260) {
                    controller.goToPreviousPage();
                  }
                },
                child: PageGridView(
                  padding: gridPadding,
                  headerSlivers: _buildScrollableHeaderSlivers(
                    context,
                    controller,
                  ),
                  crossAxisSpacing: layout.crossAxisSpacing,
                  mainAxisSpacing: layout.mainAxisSpacing,
                  mainAxisExtent: layout.mainAxisExtent,
                  childAspectRatio: layout.childAspectRatio,
                  useFixedGrid: true,
                  crossAxisCount: layout.crossAxisCount,
                  pageController: controller,
                  firstRefresh: false,
                  showPCRefreshButton: false,
                  itemBuilder: (_, i) {
                    final item = controller.list[i];
                    final isCurrent = "${item.siteId}_${item.roomId}" ==
                        CurrentRoomService.instance.currentKey;
                    return FollowUserItem(
                      item: item,
                      style: layout.itemStyle,
                      showLiveCover: AppSettingsController
                          .instance.followShowLiveCover.value,
                      showSpecialMark: AppSettingsController
                          .instance.followShowSpecialFollow.value,
                      onSpecialTap: () {
                        controller.toggleSpecialFollow(item);
                      },
                      onRemove: () {
                        controller.removeItem(item);
                      },
                      onTap: () {
                        if (PlatformUtils.supportsInlineMultiRoom &&
                            controller.multiSelectMode.value) {
                          controller.toggleMultiRoomItem(item);
                          return;
                        }
                        controller.openFollowRoom(item);
                      },
                      onLongPress: () {
                        setFollowTagDialog(controller, item);
                      },
                      playing:
                          controller.isSelectedForMultiRoom(item) || isCurrent,
                    );
                  },
                ),
              );
            },
          ),
          Obx(
            () => controller.paginationEnabled.value
                ? Positioned(
                    left: 16,
                    right: 16,
                    bottom: PlatformUtils.isMobileApp ? 12 : 18,
                    child: _buildFloatingPaginationBar(controller, context),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildScrollableHeaderSlivers(
    BuildContext context,
    FollowUserController controller,
  ) {
    final topClearance = MediaQuery.paddingOf(context).top + 68;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: topClearance),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (controller.paginationEnabled.value)
                Padding(
                  padding: AppStyle.edgeInsetsH8.copyWith(top: 8),
                  child: Text(
                    "当前页刷新只处理当前结果；刷新全部会按当前筛选结果执行完整刷新，并在手动时补齐封面与标题。",
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              _buildRefreshProgress(context),
              _buildSearchFilterBar(controller),
              Padding(
                padding: AppStyle.edgeInsetsH8,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: GlassSurface(
                    role: GlassSurfaceRole.control,
                    radius: 18,
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildGroupModeButton(
                          context,
                          label: "按状态",
                          icon: Icons.dynamic_feed_outlined,
                          selected: controller.groupMode.value ==
                              FollowGroupMode.liveStatus,
                          onTap: () => controller.setGroupMode(
                            FollowGroupMode.liveStatus,
                          ),
                        ),
                        _buildGroupModeButton(
                          context,
                          label: "按平台",
                          icon: Icons.grid_view_rounded,
                          selected: controller.groupMode.value ==
                              FollowGroupMode.platform,
                          onTap: () => controller.setGroupMode(
                            FollowGroupMode.platform,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: AppStyle.edgeInsetsA8.copyWith(top: 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Wrap(
                    spacing: 8,
                    children: controller.groupOptions.map((option) {
                      return FilterButton(
                        text: option.title,
                        selected: controller.selectedGroupId.value == option.id,
                        glass: true,
                        onTap: () {
                          controller.setGroupOption(option);
                        },
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _buildGroupModeButton(
    BuildContext context, {
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minWidth: 108, minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? colors.primary.withAlpha(26) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? colors.primary : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
              AppStyle.hGap8,
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color:
                          selected ? colors.primary : colors.onSurfaceVariant,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  _FollowLayoutSpec _resolveLayoutSpec(
    BuildContext context,
    FollowUserController controller,
  ) {
    final width = MediaQuery.of(context).size.width;
    final style = AppSettingsController.instance.followDisplayStyle.value;
    final showLiveCover =
        AppSettingsController.instance.followShowLiveCover.value;
    final mobile = PlatformUtils.isMobileApp;
    if (style == "compact") {
      return _FollowLayoutSpec(
        itemStyle: FollowUserItemStyle.compactList,
        crossAxisCount: mobile ? 1 : (width >= 1440 ? 2 : 1),
        mainAxisExtent: showLiveCover ? 77 : (mobile ? 70 : 78),
        childAspectRatio: 3.8,
        crossAxisSpacing: 12,
        mainAxisSpacing: showLiveCover ? 10 : 8,
      );
    }
    if (style == "card") {
      final crossAxisCount = mobile
          ? (width >= 720 ? 3 : 2)
          : (width >= 1680 ? 4 : (width >= 1220 ? 3 : 2));
      final availableWidth = width - 16 - (crossAxisCount - 1) * 12;
      final cardWidth = availableWidth / crossAxisCount;
      final coverHeight = cardWidth * 9 / 16;
      final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
      // 正文高度按内容实测：头像下沉 20 + 名字行 + 标题行 + 平台行 + 上下留白。
      // 操作按钮已浮到封面右上角，不再占正文高度。
      final bodyExtent = mobile
          ? (72.0 + (textScale - 1.0) * 28.0).clamp(72.0, 94.0)
          : (74.0 + (textScale - 1.0) * 28.0).clamp(74.0, 96.0);
      final cardExtent =
          showLiveCover ? coverHeight + bodyExtent : (mobile ? 220.0 : 228.0);
      return _FollowLayoutSpec(
        itemStyle: FollowUserItemStyle.card,
        crossAxisCount: crossAxisCount,
        mainAxisExtent: cardExtent,
        childAspectRatio: 0.9,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      );
    }
    return _FollowLayoutSpec(
      itemStyle: FollowUserItemStyle.defaultList,
      crossAxisCount: mobile ? 1 : (width >= 1520 ? 2 : 1),
      mainAxisExtent: showLiveCover ? 94 : (mobile ? 82 : 92),
      childAspectRatio: 3.2,
      crossAxisSpacing: 12,
      mainAxisSpacing: showLiveCover ? 10 : 8,
    );
  }

  Widget _buildSearchFilterBar(FollowUserController controller) {
    if (controller.searchKeyword.value.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: AppStyle.edgeInsetsH8.copyWith(bottom: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          InputChip(
            label: Text("搜索：${controller.searchKeyword.value}"),
            onDeleted: controller.clearSearchKeyword,
          ),
        ],
      ),
    );
  }

  Future<void> _showSearchDialog(
    BuildContext context,
    FollowUserController controller,
  ) async {
    final textController = TextEditingController(
      text: controller.searchKeyword.value,
    );
    await Utils.showDialogSafe(
      context: Get.context!,
      builder: (_) => AlertDialog(
        title: const Text("搜索主播"),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: InputDecoration(
            hintText: "只按主播名字本地搜索",
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              onPressed: () {
                textController.clear();
              },
              icon: const Icon(Icons.clear),
            ),
          ),
          onSubmitted: (value) {
            controller.setSearchKeyword(value);
            Get.back();
          },
        ),
        actions: [
          if (controller.searchKeyword.value.isNotEmpty)
            TextButton(
              onPressed: () {
                controller.clearSearchKeyword();
                Get.back();
              },
              child: const Text("清空"),
            ),
          TextButton(
            onPressed: () {
              Get.back();
            },
            child: const Text("取消"),
          ),
          FilledButton(
            onPressed: () {
              controller.setSearchKeyword(textController.text);
              Get.back();
            },
            child: const Text("搜索"),
          ),
        ],
      ),
    );
  }

  void _showDisplaySheet(
    BuildContext context,
    FollowUserController controller,
  ) {
    Utils.showBottomSheet(
      title: "显示与筛选",
      child: Obx(
        () {
          final settings = AppSettingsController.instance;
          return SingleChildScrollView(
            child: Padding(
              padding: AppStyle.edgeInsetsH8.copyWith(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text("显示样式"),
                    subtitle: Text("默认关闭封面时使用头像信息布局，开启后显示直播间封面图"),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildStyleChip(
                        controller,
                        "default",
                        "默认",
                        settings.followDisplayStyle.value,
                      ),
                      _buildStyleChip(
                        controller,
                        "compact",
                        "紧凑",
                        settings.followDisplayStyle.value,
                      ),
                      _buildStyleChip(
                        controller,
                        "card",
                        "卡片",
                        settings.followDisplayStyle.value,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text("展示直播封面"),
                    subtitle: const Text("开启后显示直播间封面图；关闭时只显示主播头像和信息"),
                    value: settings.followShowLiveCover.value,
                    onChanged: controller.setShowLiveCover,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text("显示特别关注"),
                    subtitle: const Text("开启后在关注页列表中显示已标记为特别关注的主播"),
                    value: settings.followShowSpecialFollow.value,
                    onChanged: controller.setShowSpecialFollow,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text("仅显示开播"),
                    subtitle: const Text("在当前平台/状态分组结果上再只保留已开播主播"),
                    value: settings.followOnlyLive.value,
                    onChanged: controller.setOnlyLive,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text("进入关注页后自动刷新"),
                    subtitle: const Text("先显示本地列表，再异步全量刷新；关注过多时极易触发抖音限制"),
                    value: settings.followRefreshOnEnter.value,
                    onChanged: (value) async {
                      if (value) {
                        final confirmed = await Utils.showAlertDialog(
                          "开启后，每次进入关注页都会先显示本地列表，再异步发起一次全量刷新。关注过多时，极其容易触发抖音限制，尤其是抖音关注较多时更明显。",
                          title: "风险提示",
                          confirm: "继续开启",
                        );
                        if (!confirmed) {
                          return;
                        }
                      }
                      controller.setRefreshOnEnter(value);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStyleChip(
    FollowUserController controller,
    String value,
    String label,
    String currentValue,
  ) {
    return ChoiceChip(
      label: Text(label),
      selected: currentValue == value,
      onSelected: (_) {
        controller.setDisplayStyle(value);
      },
    );
  }

  Widget _buildFloatingPaginationBar(
    FollowUserController controller,
    BuildContext context,
  ) {
    final compact = MediaQuery.sizeOf(context).width < 520;
    return SafeArea(
      top: false,
      child: Center(
        child: GlassSurface(
          role: GlassSurfaceRole.control,
          radius: 18,
          liveBackdrop: true,
          padding: AppStyle.edgeInsetsH8.add(AppStyle.edgeInsetsV4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: "上一页",
                onPressed: controller.currentDisplayPage.value > 1
                    ? controller.goToPreviousPage
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                "${controller.currentDisplayPage.value}/${controller.totalDisplayPages.value}",
              ),
              IconButton(
                tooltip: "下一页",
                onPressed: controller.currentDisplayPage.value <
                        controller.totalDisplayPages.value
                    ? controller.goToNextPage
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
              AppStyle.hGap4,
              if (compact) ...[
                IconButton(
                  tooltip: "刷新当前页",
                  onPressed: controller.refreshCurrentPageStatus,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: "刷新全部",
                  onPressed: controller.refreshAllStatus,
                  icon: const Icon(Icons.sync),
                ),
              ] else ...[
                TextButton.icon(
                  onPressed: controller.refreshCurrentPageStatus,
                  icon: const Icon(Icons.refresh),
                  label: const Text("当前页"),
                ),
                AppStyle.hGap4,
                TextButton.icon(
                  onPressed: controller.refreshAllStatus,
                  icon: const Icon(Icons.sync),
                  label: const Text("全部"),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRefreshProgress(BuildContext context) {
    final progress = FollowService.instance.refreshProgress.value;
    if (!progress.active) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: AppStyle.edgeInsetsH8.copyWith(top: 4, bottom: 4),
      child: Material(
        color: colorScheme.surfaceContainerHighest.withAlpha(
          progress.automatic ? 180 : 220,
        ),
        borderRadius: AppStyle.radius8,
        child: Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      progress.stage,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  Text("${progress.resolvedCount}/${progress.total}"),
                ],
              ),
              if (progress.detail.isNotEmpty) ...[
                AppStyle.vGap4,
                Text(
                  progress.detail,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              AppStyle.vGap8,
              LinearProgressIndicator(
                value: progress.total > 0 ? progress.percent : null,
                minHeight: 6,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void setFollowTagDialog(
    FollowUserController controller,
    FollowUser item,
  ) {
    List<FollowUserTag> copiedList = [
      controller.tagList.first,
      ...controller.tagList.skip(3),
    ];
    Rx<FollowUserTag> checkTag = copiedList
        .firstWhere(
          (tag) => tag.tag == item.tag,
          orElse: () => copiedList.first,
        )
        .obs;
    final ScrollController scrollController = ScrollController();
    Utils.showDialogSafe(
      context: Get.context!,
      builder: (_) => AlertDialog(
        contentPadding: const EdgeInsets.all(16.0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.0),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '设置标签',
                  style: TextStyle(fontSize: 18),
                ),
                IconButton(
                  icon: const Icon(Icons.check),
                  onPressed: () {
                    controller.setItemTag(item, checkTag.value);
                    Get.back();
                  },
                ),
              ],
            ),
            const Divider(),
            Obx(
              () {
                int selectedIndex = copiedList.indexOf(checkTag.value);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (selectedIndex >= 0) {
                    scrollController.animateTo(
                      selectedIndex * 60.0,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                    );
                  }
                });
                return SizedBox(
                  height: 300,
                  width: 300,
                  child: RadioGroup<FollowUserTag>(
                    groupValue: checkTag.value,
                    onChanged: (value) {
                      if (value != null) checkTag.value = value;
                    },
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: copiedList.length,
                      itemBuilder: (context, index) {
                        var tagItem = copiedList[index];
                        return Container(
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: Colors.grey.shade300,
                                width: 1.0,
                              ),
                            ),
                          ),
                          child: RadioListTile<FollowUserTag>(
                            title: Text(tagItem.tag),
                            value: tagItem,
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void showTagsManager(FollowUserController controller) {
    Utils.showBottomSheet(
      title: '标签管理',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppStyle.divider,
          ListTile(
            title: const Text("添加标签"),
            leading: const Icon(Icons.add),
            onTap: () {
              editTagDialog(controller, "添加标签");
            },
          ),
          AppStyle.divider,
          Expanded(
            child: Obx(
              () => ReorderableListView.builder(
                itemCount: controller.userTagList.length,
                itemBuilder: (context, index) {
                  FollowUserTag item = controller.userTagList[index];
                  return ListTile(
                    key: ValueKey(item.id),
                    title: GestureDetector(
                      child: Text(item.tag),
                      onLongPress: () {
                        editTagDialog(
                          controller,
                          "修改标签",
                          followUserTag: item,
                        );
                      },
                    ),
                    leading: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () {
                        controller.removeTag(item);
                      },
                    ),
                  );
                },
                onReorder: (int oldIndex, int newIndex) {
                  controller.updateTagOrder(oldIndex, newIndex);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  void editTagDialog(
    FollowUserController controller,
    String title, {
    FollowUserTag? followUserTag,
  }) {
    final TextEditingController tagEditController =
        TextEditingController(text: followUserTag?.tag);
    bool upMode = title == "添加标签";
    Utils.showDialogSafe(
      context: Get.context!,
      builder: (_) => AlertDialog(
        contentPadding: const EdgeInsets.all(16.0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.0),
        ),
        content: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(Get.context!).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontSize: 18)),
              TextField(
                controller: tagEditController,
                minLines: 1,
                maxLines: 1,
                maxLength: 8,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  contentPadding: AppStyle.edgeInsetsA12,
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: Colors.grey.withAlpha(51),
                    ),
                  ),
                ),
                onSubmitted: (_) {
                  final submitted = upMode
                      ? controller.addTag(tagEditController.text)
                      : controller.updateTagName(
                          followUserTag!,
                          tagEditController.text,
                        );
                  if (submitted) {
                    Get.back();
                  }
                },
              ),
              Container(
                margin: AppStyle.edgeInsetsB4,
                width: double.infinity,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () {
                        Get.back();
                      },
                      child: const Text('否'),
                    ),
                    TextButton(
                      onPressed: () {
                        final submitted = upMode
                            ? controller.addTag(tagEditController.text)
                            : controller.updateTagName(
                                followUserTag!,
                                tagEditController.text,
                              );
                        if (submitted) {
                          Get.back();
                        }
                      },
                      child: const Text('是'),
                    ),
                  ],
                ),
              )
            ],
          ),
        ),
      ),
    );
  }
}

class _FollowLayoutSpec {
  final FollowUserItemStyle itemStyle;
  final int crossAxisCount;
  final double mainAxisExtent;
  final double childAspectRatio;
  final double crossAxisSpacing;
  final double mainAxisSpacing;

  const _FollowLayoutSpec({
    required this.itemStyle,
    required this.crossAxisCount,
    required this.mainAxisExtent,
    required this.childAspectRatio,
    required this.crossAxisSpacing,
    required this.mainAxisSpacing,
  });
}
