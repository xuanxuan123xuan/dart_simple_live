// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/services/ohos_follow_widget_service.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/current_room_service.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/desktop_multi_window_service.dart';
import 'package:simple_live_app/services/follow_service.dart';

enum FollowSort { defaultOrder, followed, name, platform, live, watched }

enum FollowGroupMode {
  liveStatus,
  platform,
  tag,
}

/// Returns the canonical form of a user-defined follow tag name.
///
/// Keeping this rule in one place makes the add and rename paths behave the
/// same way. A null result means the input is empty after trimming or exceeds
/// the storage/UI limit.
String? normalizeFollowUserTagName(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty || normalized.characters.length > 8) {
    return null;
  }
  return normalized;
}

bool hasDuplicateFollowUserTagName(
  String normalizedName,
  Iterable<FollowUserTag> tags, {
  String? ignoreId,
}) {
  return tags.any(
    (item) => item.id != ignoreId && item.tag.trim() == normalizedName,
  );
}

class FollowGroupOption {
  final String id;
  final String title;
  final String? siteId;
  final int? liveStatus;

  const FollowGroupOption({
    required this.id,
    required this.title,
    this.siteId,
    this.liveStatus,
  });
}

class FollowUserController extends BasePageController<FollowUser> {
  static const int paginationThreshold = 400;
  StreamSubscription<dynamic>? onUpdatedIndexedStream;
  StreamSubscription<dynamic>? onUpdatedListStream;
  Timer? _currentRoomScrollTimer;
  bool _suppressCurrentRoomScroll = false;

  final followSort = FollowSort.defaultOrder.obs;
  var groupMode = FollowGroupMode.liveStatus.obs;
  var selectedGroupId = "all".obs;
  var searchKeyword = "".obs;
  var multiSelectMode = false.obs;
  final batchMode = false.obs;
  final batchKeys = <String>{}.obs;
  List<FollowUser> get batchItems => FollowService.instance.followList
      .where((item) => batchKeys.contains(item.id))
      .toList();
  void toggleBatch(FollowUser item) {
    if (!batchKeys.remove(item.id)) batchKeys.add(item.id);
  }

  void selectFiltered() =>
      batchKeys.addAll(_buildFilteredList().map((item) => item.id));
  void invertFiltered() {
    for (final item in _buildFilteredList()) {
      toggleBatch(item);
    }
  }

  Future<void> batchUnfollow() async {
    if (batchKeys.isEmpty ||
        !await Utils.showAlertDialog('确定取消关注选中的 ${batchKeys.length} 个主播吗?',
            title: '批量取消关注')) {
      return;
    }
    await FollowService.instance.batchUnfollow(batchItems);
    batchKeys.clear();
    batchMode.value = false;
    filterData();
  }

  Future<void> batchSpecial(bool enabled) async {
    await FollowService.instance.batchSpecial(batchItems, enabled);
    filterData();
  }

  RxSet<String> selectedMultiRoomKeys = <String>{}.obs;
  var selectedMultiRoomCount = 0.obs;
  var currentDisplayPage = 1.obs;
  var totalDisplayPages = 1.obs;
  var paginationEnabled = false.obs;
  final allTag = FollowUserTag(id: "0", tag: "全部", userId: []);
  RxList<FollowUserTag> get userTagList => FollowService.instance.followTagList;

  @override
  void onInit() {
    pageSize = AppSettingsController.instance.followPageSize.value;
    _restoreGroupSelection();
    unawaited(_loadInitialData());
    onUpdatedIndexedStream = EventBus.instance.listen(
      EventBus.kBottomNavigationBarClicked,
      (index) {
        if (index == 1) {
          scrollToTopOrRefresh();
        }
      },
    );
    onUpdatedListStream =
        FollowService.instance.updatedListStream.listen((event) {
      filterData();
    });
    super.onInit();
  }

  Future<void> _loadInitialData() async {
    await refreshData(forceStatus: false);
    if (AppSettingsController.instance.followRefreshOnEnter.value &&
        FollowService.instance.followList.isNotEmpty &&
        !FollowService.instance.hasFreshStatusSnapshotFor(
          FollowService.instance.followList,
        )) {
      unawaited(
        FollowService.instance.startUpdateStatus(force: false).then((_) {
          filterData();
        }),
      );
    }
  }

  void _restoreGroupSelection() {
    final settings = AppSettingsController.instance;
    groupMode.value = FollowGroupMode.values.firstWhereOrNull(
          (mode) => mode.name == settings.followGroupMode.value,
        ) ??
        FollowGroupMode.liveStatus;
    selectedGroupId.value = settings.followSelectedGroupId.value;
  }

  @override
  Future refreshData({bool forceStatus = true}) async {
    pageSize = AppSettingsController.instance.followPageSize.value;
    await FollowService.instance.loadData(
      updateStatus: forceStatus,
      forceUpdateStatus: forceStatus,
    );
    filterData();
  }

  @override
  Future<List<FollowUser>> getData(int page, int pageSize) async {
    final items = _buildFilteredList();
    final start = (page - 1) * pageSize;
    if (start >= items.length) {
      return Future.value([]);
    }
    final end = (start + pageSize).clamp(0, items.length).toInt();
    return items.sublist(start, end);
  }

  void filterData() {
    final items = _buildFilteredList();
    _rebuildPagedList(items);
    pageEmpty.value = items.isEmpty;
  }

  void _rebuildPagedList(List<FollowUser> items) {
    pageSize = AppSettingsController.instance.followPageSize.value;
    paginationEnabled.value = items.length > paginationThreshold;
    if (!paginationEnabled.value) {
      currentDisplayPage.value = 1;
      totalDisplayPages.value = 1;
      currentPage = items.isEmpty ? 1 : 2;
      canLoadMore.value = false;
      list.assignAll(items);
      _scrollToCurrentRoom(_currentRoomIndexIn(items), items.length);
      _requestVisiblePreviews(items);
      return;
    }

    final maxPageSize = ((items.length / 2).floor() + 1).clamp(2, items.length);
    final effectivePageSize = pageSize.clamp(2, maxPageSize).toInt();
    if (effectivePageSize != pageSize) {
      pageSize = effectivePageSize;
      AppSettingsController.instance.setFollowPageSize(effectivePageSize);
    }
    totalDisplayPages.value =
        (items.length / effectivePageSize).ceil().clamp(1, items.length);
    if (currentDisplayPage.value > totalDisplayPages.value) {
      currentDisplayPage.value = totalDisplayPages.value;
    }
    if (currentDisplayPage.value < 1) {
      currentDisplayPage.value = 1;
    }
    final start = (currentDisplayPage.value - 1) * effectivePageSize;
    final end = (start + effectivePageSize).clamp(0, items.length).toInt();
    list.assignAll(items.sublist(start, end));
    currentPage = currentDisplayPage.value;
    canLoadMore.value = false;
    final currentIndex = _currentRoomIndexIn(list);
    _scrollToCurrentRoom(currentIndex, list.length);
    _requestVisiblePreviews(list.toList());
  }

  List<FollowUser> get currentPageTargets => list.toList();

  String get currentRefreshScopeKey {
    final mode = groupMode.value == FollowGroupMode.liveStatus
        ? "live"
        : groupMode.value.name;
    return "${currentDisplayPage.value}:${selectedGroupId.value}:$mode";
  }

  Future<void> refreshCurrentPageStatus() async {
    final pageItems =
        paginationEnabled.value ? currentPageTargets : _buildFilteredList();
    await FollowService.instance.refreshSelectedStatus(
      FollowService.instance.buildPageFrontTargets(pageItems),
      force: true,
      scope: FollowRefreshScope.page(
        scopeKey: FollowService.instance.buildPageRefreshScopeKey(
          currentRefreshScopeKey,
        ),
      ),
    );
    filterData();
  }

  Future<void> refreshAllStatus() async {
    await FollowService.instance.refreshSelectedStatus(
      _buildFilteredList(),
      includeAllNormals: true,
      force: true,
      scope: const FollowRefreshScope.all(),
      // The all-refresh action is latency-sensitive: wait only for live
      // status.  The current page's visible cards will refresh their metadata
      // through filterData() -> refreshVisiblePreviews() in the background.
      allowDetailRefresh: false,
    );
    filterData();
  }

  void goToNextPage() {
    if (!paginationEnabled.value ||
        currentDisplayPage.value >= totalDisplayPages.value) {
      return;
    }
    currentDisplayPage.value += 1;
    filterData();
  }

  void goToPreviousPage() {
    if (!paginationEnabled.value || currentDisplayPage.value <= 1) {
      return;
    }
    currentDisplayPage.value -= 1;
    filterData();
  }

  int _currentRoomIndexIn(List<FollowUser> items) {
    final currentKey = CurrentRoomService.instance.currentKey;
    if (currentKey.isEmpty) {
      return -1;
    }
    return items
        .indexWhere((item) => "${item.siteId}_${item.roomId}" == currentKey);
  }

  void _cancelCurrentRoomScroll({bool stopActiveAnimation = false}) {
    _currentRoomScrollTimer?.cancel();
    _currentRoomScrollTimer = null;
    if (stopActiveAnimation && scrollController.hasClients) {
      scrollController.jumpTo(scrollController.offset);
    }
  }

  void _scrollToCurrentRoom(int index, int visibleCount) {
    _cancelCurrentRoomScroll();
    // A follow refresh can finish while the live-room route is on top of this
    // page. Do not queue a scroll in that case, because the hidden page keeps
    // the same controller and would apply the offset after returning.
    if (index < 0 ||
        index >= visibleCount ||
        _suppressCurrentRoomScroll ||
        Get.currentRoute != RoutePath.kFollowUser) {
      return;
    }

    final currentRoomKey = CurrentRoomService.instance.currentKey;
    _currentRoomScrollTimer = Timer(const Duration(milliseconds: 80), () {
      _currentRoomScrollTimer = null;
      if (Get.currentRoute != RoutePath.kFollowUser ||
          CurrentRoomService.instance.currentKey != currentRoomKey) {
        return;
      }
      if (!scrollController.hasClients) {
        return;
      }
      final targetOffset = (index * 132.0).clamp(
        0.0,
        scrollController.position.maxScrollExtent,
      );
      scrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    });
  }

  List<FollowUser> _distinctFollowUsers(Iterable<FollowUser> items) {
    final result = <FollowUser>[];
    final seenIds = <String>{};
    for (final item in items) {
      final id = item.id.trim().isNotEmpty
          ? item.id.trim()
          : "${item.siteId}_${item.roomId}";
      if (seenIds.add(id)) {
        result.add(item);
      }
    }
    return result;
  }

  bool _shouldDisplayFollowUser(FollowUser item) {
    return AppSettingsController.instance.followShowSpecialFollow.value ||
        !item.isSpecialFollow;
  }

  List<FollowGroupOption> get groupOptions {
    final options = <FollowGroupOption>[
      const FollowGroupOption(id: "all", title: "全部"),
    ];
    if (groupMode.value == FollowGroupMode.liveStatus) {
      options.addAll(const [
        FollowGroupOption(id: "live", title: "直播中", liveStatus: 2),
        FollowGroupOption(id: "not_live", title: "未开播", liveStatus: 1),
        FollowGroupOption(id: "unknown", title: "未确认", liveStatus: 0),
      ]);
    } else if (groupMode.value == FollowGroupMode.tag) {
      options.addAll(userTagList.map(
        (tag) => FollowGroupOption(id: "tag:${tag.id}", title: tag.tag),
      ));
    } else {
      final siteIds = FollowService.instance.followList
          .where(_shouldDisplayFollowUser)
          .map((item) => item.siteId)
          .toSet()
          .toList();
      final siteSort = Sites.supportSites.map((site) => site.id).toList();
      siteIds.sort((a, b) {
        final aIndex = siteSort.indexOf(a);
        final bIndex = siteSort.indexOf(b);
        if (aIndex < 0 && bIndex < 0) {
          return a.compareTo(b);
        }
        if (aIndex < 0) {
          return 1;
        }
        if (bIndex < 0) {
          return -1;
        }
        return aIndex.compareTo(bIndex);
      });
      for (final siteId in siteIds) {
        final site = Sites.allSites[siteId];
        options.add(
          FollowGroupOption(
            id: "site:$siteId",
            title: site?.name ?? siteId,
            siteId: siteId,
          ),
        );
      }
    }
    return options;
  }

  List<FollowUser> _filterBySelectedGroup() {
    FollowGroupOption? selected;
    for (final option in groupOptions) {
      if (option.id == selectedGroupId.value) {
        selected = option;
        break;
      }
    }
    final source = FollowService.instance.followList.where(
      _shouldDisplayFollowUser,
    );
    if (selected == null || selected.id == "all") {
      if (selected == null) {
        selectedGroupId.value = "all";
        _saveGroupSelection();
      }
      return FollowService.instance.sortFollowUsers(
        _distinctFollowUsers(source),
      );
    }
    if (groupMode.value == FollowGroupMode.tag) {
      final name = selected.title;
      return FollowService.instance.sortFollowUsers(
        _distinctFollowUsers(
            source.where((item) => item.tagNames.contains(name))),
      );
    }
    final liveStatus = selected.liveStatus;
    if (liveStatus != null) {
      return FollowService.instance.sortFollowUsers(
        _distinctFollowUsers(
          source.where((item) => item.displayLiveStatus == liveStatus),
        ),
      );
    }
    final siteId = selected.siteId;
    if (siteId != null) {
      return FollowService.instance.sortFollowUsers(
        _distinctFollowUsers(source.where((item) => item.siteId == siteId)),
      );
    }
    return FollowService.instance.sortFollowUsers(
      _distinctFollowUsers(source),
    );
  }

  List<FollowUser> _buildFilteredList() {
    Iterable<FollowUser> items = _filterBySelectedGroup();
    if (AppSettingsController.instance.followOnlyLive.value) {
      items = items.where((item) => item.displayLiveStatus == 2);
    }
    final keyword = searchKeyword.value.trim().toLowerCase();
    if (keyword.isNotEmpty) {
      items = items.where(
        (item) => item.userName.toLowerCase().contains(keyword),
      );
    }
    final result =
        FollowService.instance.sortFollowUsers(_distinctFollowUsers(items));
    if (followSort.value == FollowSort.defaultOrder) return result;
    final history = <String, DateTime>{
      if (followSort.value == FollowSort.watched)
        for (final entry in DBService.instance.getHistores())
          entry.id: entry.updateTime,
    };
    final textOrder = LiveTextOrder();
    result.sort((a, b) {
      if (a.inPinnedSequence != b.inPinnedSequence) {
        return a.inPinnedSequence ? -1 : 1;
      }
      if (a.inPinnedSequence) {
        final order = a.specialFollowOrder.compareTo(b.specialFollowOrder);
        if (order != 0) return order;
      }
      final comparison = switch (followSort.value) {
        FollowSort.defaultOrder => 0,
        FollowSort.followed => b.addTime.compareTo(a.addTime),
        FollowSort.name => textOrder.compare(a.userName, b.userName),
        FollowSort.platform => textOrder.compare(
            Sites.allSites[a.siteId]?.name ?? a.siteId,
            Sites.allSites[b.siteId]?.name ?? b.siteId),
        FollowSort.live => b.displayLiveStatus.compareTo(a.displayLiveStatus),
        FollowSort.watched => (history[b.id] ?? DateTime(1970))
            .compareTo(history[a.id] ?? DateTime(1970)),
      };
      return comparison != 0 ? comparison : a.id.compareTo(b.id);
    });
    return result;
  }

  void setSearchKeyword(String value) {
    searchKeyword.value = value.trim();
    currentDisplayPage.value = 1;
    filterData();
  }

  void clearSearchKeyword() {
    if (searchKeyword.value.isEmpty) {
      return;
    }
    searchKeyword.value = "";
    currentDisplayPage.value = 1;
    filterData();
  }

  void _requestVisiblePreviews(List<FollowUser> items) {
    if (items.isEmpty) {
      return;
    }
    unawaited(FollowService.instance.refreshVisiblePreviews(items));
  }

  void setDisplayStyle(String value) {
    AppSettingsController.instance.setFollowDisplayStyle(value);
    filterData();
  }

  void setOnlyLive(bool value) {
    AppSettingsController.instance.setFollowOnlyLive(value);
    currentDisplayPage.value = 1;
    filterData();
  }

  void setRefreshOnEnter(bool value) {
    AppSettingsController.instance.setFollowRefreshOnEnter(value);
  }

  void setShowLiveCover(bool value) {
    AppSettingsController.instance.setFollowShowLiveCover(value);
    filterData();
  }

  void setShowSpecialFollow(bool value) {
    AppSettingsController.instance.setFollowShowSpecialFollow(value);
    currentDisplayPage.value = 1;
    filterData();
  }

  void setGroupMode(FollowGroupMode mode) {
    currentDisplayPage.value = 1;
    groupMode.value = mode;
    selectedGroupId.value = "all";
    _saveGroupSelection();
    filterData();
  }

  void setGroupOption(FollowGroupOption option) {
    currentDisplayPage.value = 1;
    selectedGroupId.value = option.id;
    _saveGroupSelection();
    filterData();
  }

  void _saveGroupSelection() {
    AppSettingsController.instance.setFollowGroupSelection(
      mode: groupMode.value.name,
      groupId: selectedGroupId.value,
    );
  }

  void removeItem(FollowUser item) async {
    var result =
        await Utils.showAlertDialog("确定要取消关注${item.userName}吗?", title: "取消关注");
    if (!result) {
      return;
    }
    if (item.siteId == Constant.kXiaohongshu) {
      await FollowService.instance.removeXiaohongshuFollow(
        roomId: item.roomId,
        hostId: item.xiaohongshuHostId,
      );
    } else {
      await _detachTag(item);
      await DBService.instance.deleteFollow(item.id);
    }
    await refreshData(forceStatus: false);
    await OhosFollowWidgetService.syncSnapshot(
        FollowService.instance.followList);
  }

  bool isSelectedForMultiRoom(FollowUser item) {
    return selectedMultiRoomKeys.contains(item.id);
  }

  void toggleMultiSelectMode() {
    // 退出多选始终允许：已进入多选后窗口被缩小（分屏 / 折叠屏）时，
    // 门禁会转为不支持，此时若一并拦住退出就会卡在多选态里出不来。
    if (!multiSelectMode.value && !PlatformUtils.supportsInlineMultiRoom) {
      return;
    }
    multiSelectMode.value = !multiSelectMode.value;
    if (!multiSelectMode.value) {
      selectedMultiRoomKeys.clear();
      selectedMultiRoomCount.value = 0;
    }
  }

  void toggleMultiRoomItem(FollowUser item) {
    if (!PlatformUtils.supportsInlineMultiRoom) {
      return;
    }
    if (item.displayLiveStatus != 2) {
      SmartDialog.showToast("只能选择直播中的关注");
      return;
    }
    if (selectedMultiRoomKeys.contains(item.id)) {
      selectedMultiRoomKeys.remove(item.id);
      selectedMultiRoomCount.value = selectedMultiRoomKeys.length;
      return;
    }
    if (PlatformUtils.isMobileApp &&
        selectedMultiRoomKeys.length >= PlatformUtils.mobileMultiRoomMax) {
      SmartDialog.showToast("移动端最多支持4个直播间");
      return;
    }
    selectedMultiRoomKeys.add(item.id);
    selectedMultiRoomCount.value = selectedMultiRoomKeys.length;
  }

  void openSelectedMultiRooms() async {
    final unavailableReason = PlatformUtils.inlineMultiRoomUnavailableReason;
    if (unavailableReason != null) {
      SmartDialog.showToast(unavailableReason);
      return;
    }
    final selected = list
        .where((item) =>
            selectedMultiRoomKeys.contains(item.id) &&
            item.displayLiveStatus == 2 &&
            Sites.allSites.containsKey(item.siteId))
        .map(MultiRoomItem.fromFollow)
        .toList();
    if (selected.length < 2) {
      SmartDialog.showToast("至少选择 2 个直播中的关注");
      return;
    }
    if (PlatformUtils.isMobileApp &&
        selected.length > PlatformUtils.mobileMultiRoomMax) {
      SmartDialog.showToast("移动端最多支持4个直播间");
      return;
    }
    if (await DesktopMultiWindowService.openRooms(selected)) {
      return;
    }
    AppNavigator.toMultiRoom(selected);
  }

  void toggleSpecialFollow(FollowUser item) async {
    await FollowService.instance.updateSpecialFollow(
      item,
      !item.isSpecialFollow,
    );
    filterData();
  }

  Future<void> openFollowRoom(FollowUser item) async {
    _suppressCurrentRoomScroll = true;
    _cancelCurrentRoomScroll(stopActiveAnimation: true);
    final resolved =
        await FollowService.instance.resolveFollowBeforeEnter(item);
    final site = Sites.allSites[resolved.siteId];
    if (site == null) {
      _suppressCurrentRoomScroll = false;
      return;
    }
    try {
      await AppNavigator.toLiveRoomDetail(
        site: site,
        roomId: resolved.roomId,
        xiaohongshuHostId: resolved.xiaohongshuHostId,
      );
    } finally {
      if (Get.currentRoute == RoutePath.kFollowUser) {
        _suppressCurrentRoomScroll = false;
      }
    }
  }

  Future<void> _detachTag(FollowUser item) async {
    await FollowService.instance
        .editFollowTags([item], remove: item.tagNames.toList());
  }

  Future<void> setItemTag(FollowUser item, FollowUserTag target) async {
    await FollowService.instance.editFollowTags(
      [item],
      add: target == allTag ? [] : [target.tag],
      remove: item.tagNames.where((name) => name != target.tag).toList(),
    );
    filterData();
  }

  Future<void> removeTag(FollowUserTag tag) async {
    await FollowService.instance.replaceFollowTag(tag);
    filterData();
  }

  String? validateTagName(String input, {FollowUserTag? editing}) {
    final name = normalizeFollowUserTagName(input);
    if (name == null) {
      return input.trim().isEmpty ? "标签名不能为空" : "标签名不能超过8个字符";
    }
    if (name == editing?.tag) return null;
    if (const {"全部", "直播中", "未开播", "未确认"}.contains(name) ||
        hasDuplicateFollowUserTagName(name, userTagList,
            ignoreId: editing?.id)) {
      return "标签名已存在";
    }
    return null;
  }

  Future<void> saveTag(String input, {FollowUserTag? editing}) async {
    final error = validateTagName(input, editing: editing);
    if (error != null) throw ArgumentError(error);
    final name = input.trim();
    if (editing == null) {
      await FollowService.instance.addFollowUserTag(name);
    } else if (name != editing.tag) {
      await FollowService.instance.replaceFollowTag(editing, newName: name);
      filterData();
    }
  }

  @override
  void onClose() {
    FollowService.instance.cancelFollowPageRefresh();
    _cancelCurrentRoomScroll();
    onUpdatedIndexedStream?.cancel();
    onUpdatedListStream?.cancel();
    super.onClose();
  }
}
