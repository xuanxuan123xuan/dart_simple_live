import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/follow_user/follow_group_bar.dart';
import 'package:simple_live_app/modules/follow_user/follow_tag_manager.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_navigation_layout.dart';
import 'package:simple_live_app/modules/multi_room/desktop_multi_room_dialog.dart';
import 'package:simple_live_app/modules/sync/profile_backup/profile_backup_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/current_room_service.dart';
import 'package:simple_live_app/services/desktop_multi_window_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/filter_button.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/glass/glass_popup_menu.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_scroll_edge.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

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
      appBar: AdaptiveBar(
        native: Obx(() => _nativeBar(context, controller)),
        fallback: _flutterBar(context, controller),
      ),
      body: IosScrollEdge.title(
        child:
            Builder(builder: (bodyContext) => _body(bodyContext, controller)),
      ),
    );
  }

  Map<String, BarAction> _batchActions(FollowUserController controller) {
    final selected = controller.batchKeys.isNotEmpty;
    return {
      'all': BarAction('全选筛选结果', 'checkmark.circle', controller.selectFiltered,
          icon: Icons.select_all),
      'invert': BarAction(
          '反选筛选结果', 'arrow.left.arrow.right', controller.invertFiltered,
          icon: Icons.flip_to_back),
      'tags': BarAction(
          '编辑标签',
          'tag',
          selected
              ? () => FollowTagManager(controller: controller)
                  .pickForItems(controller.batchItems)
              : null,
          icon: Remix.price_tag_line),
      'special': BarAction('设为特别关注', 'star.fill',
          selected ? () => controller.batchSpecial(true) : null,
          icon: Icons.star),
      'normal': BarAction('取消特别关注', 'star',
          selected ? () => controller.batchSpecial(false) : null,
          icon: Icons.star_border),
      'delete': BarAction(
          '取消关注', 'heart.slash', selected ? controller.batchUnfollow : null,
          icon: Remix.dislike_line),
      'exit': BarAction('退出多选', 'xmark', () {
        controller.batchKeys.clear();
        controller.batchMode.value = false;
      }, icon: Icons.close),
    };
  }

  Widget _nativeBar(BuildContext context, FollowUserController controller) {
    final batch = controller.batchMode.value;
    final count = controller.batchKeys.length;
    final selecting = controller.multiSelectMode.value;
    final rooms = controller.selectedMultiRoomKeys.length;
    final searching = controller.searchKeyword.value.isNotEmpty;
    final updating = FollowService.instance.updating.value;
    return NativeTopBar(
      back: false,
      title: batch
          ? '已选 $count'
          : selecting
              ? '同屏（$rooms）'
              : '关注',
      actions: [
        if (batch)
          BarAction('批量操作', 'checklist', null,
              children: _batchActions(controller).values.toList()),
        if (PlatformUtils.supportsInlineMultiRoomOf(context) && selecting)
          BarAction('取消多选', 'xmark', controller.toggleMultiSelectMode),
        BarAction('搜索主播', 'magnifyingglass',
            () => _showSearchDialog(context, controller),
            selected: searching),
        BarAction('显示与筛选', 'slider.horizontal.3',
            () => _showDisplaySheet(context, controller)),
        if (PlatformUtils.supportsInlineMultiRoomOf(context))
          BarAction(
              selecting ? '开始同屏（$rooms）' : '多开',
              'square.grid.2x2',
              batch || (selecting && rooms < 2)
                  ? null
                  : selecting
                      ? controller.openSelectedMultiRooms
                      : controller.toggleMultiSelectMode,
              selected: selecting,
              showLabel: true),
        BarAction(updating ? '正在刷新' : '刷新', 'arrow.clockwise',
            updating ? null : controller.refreshData),
        BarAction('更多', 'ellipsis', null, children: [
          BarAction(
              '置顶管理', 'pin', () => Get.toNamed(RoutePath.kFollowPinManagement)),
          BarAction(
              '数据管理',
              'folder',
              () => Get.toNamed(RoutePath.kProfileBackup,
                  arguments: ProfileBackupController.kFollowDataArgument)),
          BarAction('标签管理', 'tag', () => FollowTagManager.show(controller)),
          BarAction('批量管理', 'checklist', () {
            if (controller.multiSelectMode.value) {
              controller.toggleMultiSelectMode();
            }
            controller.batchMode.value = true;
          }),
        ]),
      ],
    );
  }

  AppBar _flutterBar(BuildContext context, FollowUserController controller) =>
      AppBar(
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
              fallbackBorder: true,
              child: SizedBox.expand(),
            ),
          ),
        ),
        titleSpacing: 8,
        title: Text(MediaQuery.sizeOf(context).width < 380 ? "关注" : "关注用户"),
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
            Obx(() {
              final mode = DesktopMultiWindowService.isSupported
                  ? AppSettingsController.instance.desktopMultiRoomMode.value
                  : DesktopMultiRoomMode.inline;
              final selecting = controller.multiSelectMode.value;
              final windows = mode == DesktopMultiRoomMode.windows;
              final start = windows ? "开始分窗" : "开始同屏";
              return TextButton.icon(
                onPressed: controller.batchMode.value
                    ? null
                    : selecting
                        ? controller.openSelectedMultiRooms
                        : () async {
                            if (mode == null) {
                              final chosen = await chooseDesktopMultiRoomMode(
                                context,
                                AppSettingsController.instance,
                              );
                              if (!chosen || !mounted) return;
                            }
                            controller.toggleMultiSelectMode();
                          },
                icon: Icon(windows ? Icons.filter_none : Icons.grid_view),
                label: Text(
                  selecting
                      ? "$start(${controller.selectedMultiRoomKeys.length})"
                      : mode?.label ?? "多开",
                ),
              );
            }),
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
          Obx(() {
            if (!controller.batchMode.value) return const SizedBox.shrink();
            final actions = _batchActions(controller);
            return GlassPopupMenu<String>(
              tooltip: '批量操作',
              icon: Badge(
                  label: Text('${controller.batchKeys.length}'),
                  child: const Icon(Icons.checklist)),
              items: [
                for (final entry in actions.entries)
                  GlassPopupMenuItem(entry.key, entry.value.label,
                      icon: entry.value.icon,
                      enabled: entry.value.invoke != null),
              ],
              onSelected: (key) => actions[key]?.invoke?.call(),
            );
          }),
          GlassPopupMenu<String>(
            tooltip: "更多",
            icon: const Icon(Icons.more_vert),
            items: const [
              GlassPopupMenuItem("pins", "置顶管理", icon: Icons.push_pin_outlined),
              GlassPopupMenuItem("data", "数据管理",
                  icon: Remix.file_transfer_line),
              GlassPopupMenuItem("tags", "标签管理", icon: Remix.price_tag_line),
              GlassPopupMenuItem("batch", "批量管理", icon: Icons.checklist),
            ],
            onSelected: (value) {
              switch (value) {
                case "pins":
                  Get.toNamed(RoutePath.kFollowPinManagement);
                  break;
                case "data":
                  Get.toNamed(
                    RoutePath.kProfileBackup,
                    arguments: ProfileBackupController.kFollowDataArgument,
                  );
                  break;
                case "batch":
                  if (controller.multiSelectMode.value) {
                    controller.toggleMultiSelectMode();
                  }
                  controller.batchMode.value = true;
                  break;
                case "tags":
                  FollowTagManager.show(controller);
                  break;
              }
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
      );

  Widget _body(BuildContext context, FollowUserController controller) => Stack(
        children: [
          Obx(
            () {
              // Establish the dependency for the selected multi-room count.
              controller.selectedMultiRoomCount.value;
              controller.batchKeys.length;
              controller.batchMode.value;
              final layout = _resolveLayoutSpec(context, controller);
              final gridPadding = EdgeInsets.only(
                left: 8,
                right: 8,
                bottom: IndexedNavigationLayout.listBottom(context),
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
                  refreshHeaderIndex: 1,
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
                        if (controller.batchMode.value) {
                          controller.toggleBatch(item);
                          return;
                        }
                        if (PlatformUtils.supportsInlineMultiRoom &&
                            controller.multiSelectMode.value) {
                          controller.toggleMultiRoomItem(item);
                          return;
                        }
                        controller.openFollowRoom(item);
                      },
                      onLongPress: () {
                        FollowTagManager(controller: controller).pickFor(item);
                      },
                      playing: controller.batchMode.value
                          ? controller.batchKeys.contains(item.id)
                          : controller.isSelectedForMultiRoom(item) ||
                              isCurrent,
                      playingLabel: controller.batchMode.value ? '已选中' : '正在观看',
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
      );

  List<Widget> _buildScrollableHeaderSlivers(
    BuildContext context,
    FollowUserController controller,
  ) {
    final topClearance = MediaQuery.paddingOf(context).top + 12;
    final groups = controller.groupOptions;
    final selectedGroup = controller.selectedGroupId.value;
    return [
      // Insert the refresh header after the app-bar clearance, as on home.
      SliverToBoxAdapter(child: SizedBox(height: topClearance)),
      SliverToBoxAdapter(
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
                child: FollowGroupBar(
                  group: controller.groupMode.value,
                  sort: controller.followSort.value,
                  onGroupChanged: controller.setGroupMode,
                  onSortChanged: (value) {
                    controller.followSort.value = value;
                    controller.filterData();
                  },
                ),
              ),
            ),
            Padding(
              padding: AppStyle.edgeInsetsA8.copyWith(top: 8),
              child: IosSegments(
                  items: [
                    for (final option in groups)
                      IosSegment(option.id, option.title)
                  ],
                  selectedIndex:
                      groups.indexWhere((option) => option.id == selectedGroup),
                  onSelected: (index) =>
                      controller.setGroupOption(groups[index]),
                  height: 44,
                  fallback: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Wrap(
                      spacing: 8,
                      children: groups.map((option) {
                        return FilterButton(
                          text: option.title,
                          selected: selectedGroup == option.id,
                          glass: Theme.of(context).platform !=
                              TargetPlatform.iOS,
                          onTap: () {
                            controller.setGroupOption(option);
                          },
                        );
                      }).toList(),
                    ),
                  )),
            ),
          ],
        ),
      ),
    ];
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
    if (IosPanel.available) {
      final keyword = controller.searchKeyword.value;
      final result = await IosPanel.show(
        title: '搜索主播',
        kind: 'form',
        items: [
          {
            'id': 'query',
            'kind': 'text',
            'value': keyword,
            'label': '主播名字',
            'placeholder': '只按主播名字本地搜索',
          }
        ],
        actions: [
          {'id': 'search', 'label': '搜索'},
          if (keyword.isNotEmpty) {'id': 'clear', 'label': '清空'},
        ],
      );
      if (!context.mounted || controller.isClosed) return;
      if (result.handled) {
        if (result.action == 'clear') controller.clearSearchKeyword();
        if (result.action == 'search') {
          controller.setSearchKeyword(result.values['query'] as String);
        }
        return;
      }
    }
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
    ).whenComplete(textController.dispose);
  }

  Future<void> _showDisplaySheet(
    BuildContext context,
    FollowUserController controller,
  ) async {
    if (IosPanel.available) {
      final settings = AppSettingsController.instance;
      const styles = ['default', 'compact', 'card'];
      final result = await IosPanel.show(
        title: '显示与筛选',
        items: [
          {
            'id': 'style',
            'kind': 'segments',
            'label': '显示样式',
            'labels': ['默认', '紧凑', '卡片'],
            'value': styles.indexOf(settings.followDisplayStyle.value),
          },
          {
            'id': 'cover',
            'kind': 'toggle',
            'label': '展示直播封面',
            'value': settings.followShowLiveCover.value
          },
          {
            'id': 'special',
            'kind': 'toggle',
            'label': '显示特别关注',
            'value': settings.followShowSpecialFollow.value
          },
          {
            'id': 'live',
            'kind': 'toggle',
            'label': '仅显示开播',
            'value': settings.followOnlyLive.value
          },
          {
            'id': 'refresh',
            'kind': 'toggle',
            'label': '进入关注页后自动刷新',
            'value': settings.followRefreshOnEnter.value,
            'subtitle': '先显示本地列表，再异步全量刷新。关注过多时极易触发抖音限制。'
          },
        ],
        actions: [
          {'id': 'apply', 'label': '应用'}
        ],
      );
      if (!context.mounted || controller.isClosed) return;
      if (result.handled) {
        if (result.action != 'apply') return;
        final values = result.values;
        final style = values['style'] as int;
        if (style >= 0 &&
            style < styles.length &&
            styles[style] != settings.followDisplayStyle.value) {
          controller.setDisplayStyle(styles[style]);
        }
        if (values['cover'] != settings.followShowLiveCover.value) {
          controller.setShowLiveCover(values['cover'] as bool);
        }
        if (values['special'] != settings.followShowSpecialFollow.value) {
          controller.setShowSpecialFollow(values['special'] as bool);
        }
        if (values['live'] != settings.followOnlyLive.value) {
          controller.setOnlyLive(values['live'] as bool);
        }
        final refresh = values['refresh'] as bool;
        if (refresh == settings.followRefreshOnEnter.value) return;
        if (refresh &&
            !await Utils.showAlertDialog(
              '每次进入关注页都会发起全量刷新。关注过多时极易触发抖音限制，尤其是抖音关注较多时。',
              title: '风险提示',
              confirm: '继续开启',
            )) {
          return;
        }
        if (context.mounted && !controller.isClosed) {
          controller.setRefreshOnEnter(refresh);
        }
        return;
      }
    }
    Utils.showBottomSheet(
      title: "显示与筛选",
      child: Obx(
        () {
          final settings = AppSettingsController.instance;
          const styles = [
            IosSegment('default', '默认'),
            IosSegment('compact', '紧凑'),
            IosSegment('card', '卡片'),
          ];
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
                  IosSegments(
                    items: styles,
                    selectedIndex: styles.indexWhere((style) =>
                        style.id == settings.followDisplayStyle.value),
                    onSelected: (i) => controller.setDisplayStyle(styles[i].id),
                    fallback: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final style in styles)
                          _buildStyleChip(controller, style.id, style.label,
                              settings.followDisplayStyle.value),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  GlassSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text("展示直播封面"),
                    subtitle: const Text("开启后显示直播间封面图；关闭时只显示主播头像和信息"),
                    value: settings.followShowLiveCover.value,
                    onChanged: controller.setShowLiveCover,
                  ),
                  GlassSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text("显示特别关注"),
                    subtitle: const Text("开启后在关注页列表中显示已标记为特别关注的主播"),
                    value: settings.followShowSpecialFollow.value,
                    onChanged: controller.setShowSpecialFollow,
                  ),
                  const SizedBox(height: 8),
                  GlassSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text("仅显示开播"),
                    subtitle: const Text("在当前分组中仅保留已开播主播"),
                    value: settings.followOnlyLive.value,
                    onChanged: controller.setOnlyLive,
                  ),
                  GlassSwitchTile(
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
    final page = controller.currentDisplayPage.value;
    final total = controller.totalDisplayPages.value;
    return SafeArea(
      top: false,
      child: Center(
        child: IosActionBar(
          floating: true,
          width: compact ? 286 : 440,
          splitAt: 1,
          status: '$page/$total',
          actions: [
            IosAction('上一页', 'chevron.left',
                page > 1 ? controller.goToPreviousPage : null),
            IosAction('下一页', 'chevron.right',
                page < total ? controller.goToNextPage : null),
            IosAction(
                '刷新当前页', 'arrow.clockwise', controller.refreshCurrentPageStatus,
                showLabel: !compact),
            IosAction('刷新全部', 'arrow.triangle.2.circlepath',
                controller.refreshAllStatus,
                showLabel: !compact),
          ],
          fallback: GlassSurface(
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
                  AppStyle.hGap4,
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
