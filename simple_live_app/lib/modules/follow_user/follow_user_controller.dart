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
import 'package:simple_live_app/app/log.dart';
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

enum FollowGroupMode {
  liveStatus,
  platform,
}

/// Returns the canonical form of a user-defined follow tag name.
///
/// Keeping this rule in one place makes the add and rename paths behave the
/// same way. A null result means the input is empty after trimming or exceeds
/// the storage/UI limit.
String? normalizeFollowUserTagName(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty || normalized.length > 8) {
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

  var groupMode = FollowGroupMode.liveStatus.obs;
  var selectedGroupId = "all".obs;
  var searchKeyword = "".obs;
  var multiSelectMode = false.obs;
  RxSet<String> selectedMultiRoomKeys = <String>{}.obs;
  var selectedMultiRoomCount = 0.obs;
  var currentDisplayPage = 1.obs;
  var totalDisplayPages = 1.obs;
  var paginationEnabled = false.obs;
  RxList<FollowUserTag> tagList = [
    FollowUserTag(id: "0", tag: "全部", userId: []),
    FollowUserTag(id: "1", tag: "直播中", userId: []),
    FollowUserTag(id: "2", tag: "未开播", userId: []),
    FollowUserTag(id: "3", tag: "未确认", userId: []),
  ].obs;

  // 用户自定义标签
  RxList<FollowUserTag> userTagList = <FollowUserTag>[].obs;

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
    groupMode.value = settings.followGroupMode.value == "platform"
        ? FollowGroupMode.platform
        : FollowGroupMode.liveStatus;
    selectedGroupId.value = settings.followSelectedGroupId.value;
  }

  @override
  Future refreshData({bool forceStatus = true}) async {
    pageSize = AppSettingsController.instance.followPageSize.value;
    await FollowService.instance.loadData(
      updateStatus: forceStatus,
      forceUpdateStatus: forceStatus,
    );
    updateTagList();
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

  void updateTagList() {
    userTagList.assignAll(FollowService.instance.followTagList);
    tagList.value = tagList.take(3).toList();
    for (var i in userTagList) {
      if (!tagList.contains(i)) {
        tagList.add(i);
      }
    }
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
    final mode =
        groupMode.value == FollowGroupMode.platform ? "platform" : "live";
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
      selectedGroupId.value = "all";
      return FollowService.instance.sortFollowUsers(
        _distinctFollowUsers(source),
      );
    }
    final liveStatus = selected.liveStatus;
    if (liveStatus != null) {
      return FollowService.instance.sortFollowUsers(
        _distinctFollowUsers(
          source.where((item) => item.liveStatus.value == liveStatus),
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
      items = items.where((item) => item.liveStatus.value == 2);
    }
    final keyword = searchKeyword.value.trim().toLowerCase();
    if (keyword.isNotEmpty) {
      items = items.where(
        (item) => item.userName.toLowerCase().contains(keyword),
      );
    }
    return FollowService.instance.sortFollowUsers(_distinctFollowUsers(items));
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
    groupMode.value = mode;
    selectedGroupId.value = "all";
    _saveGroupSelection();
    filterData();
  }

  void setGroupOption(FollowGroupOption option) {
    selectedGroupId.value = option.id;
    _saveGroupSelection();
    filterData();
  }

  void _saveGroupSelection() {
    AppSettingsController.instance.setFollowGroupSelection(
      mode: groupMode.value == FollowGroupMode.platform
          ? "platform"
          : "liveStatus",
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
      for (final tag in tagList) {
        if (tag.userId.remove(item.id)) updateTag(tag);
      }
      await DBService.instance.deleteFollow(item.id);
    }
    await refreshData(forceStatus: false);
    await OhosFollowWidgetService.syncSnapshot(FollowService.instance.followList);
  }

  void updateItem(FollowUser item) {
    FollowService.instance.addFollow(item);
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
    if (item.liveStatus.value != 2) {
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
            item.liveStatus.value == 2 &&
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

  // 修改item的标签
  void setItemTag(FollowUser item, FollowUserTag targetTag) {
    FollowUserTag tarTag = targetTag;
    FollowUserTag curTag = tagList.firstWhere((tag) => tag.tag == item.tag);
    // 从当前标签（非全部）删除item 向目标标签(全部包含所有item == 非全部)添加item
    curTag.userId.remove(item.id);
    tarTag.userId.addIf(!tarTag.userId.contains(item.id), item.id);
    // 数据库更新
    item.tag = tarTag.tag;
    updateTag(curTag);
    updateTag(tarTag);
    updateItem(item);
    filterData();
  }

  Future<void> removeTag(FollowUserTag tag) async {
    // 将tag下的所有follow设置为全部
    for (var i in tag.userId) {
      var follow = DBService.instance.followBox.get(i);
      if (follow != null) {
        follow.tag = "全部";
        updateItem(follow);
      }
    }
    await FollowService.instance.delFollowUserTag(tag);
    updateTagList();
    Log.i('删除tag${tag.tag}');
  }

  bool addTag(String tag) {
    final normalizedTag = normalizeFollowUserTagName(tag);
    if (normalizedTag == null) {
      SmartDialog.showToast(
        tag.trim().isEmpty ? "标签名不能为空" : "标签名不能超过8个字符",
      );
      return false;
    }
    if (hasDuplicateFollowUserTagName(normalizedTag, tagList)) {
      SmartDialog.showToast("标签名重复，添加失败");
      return false;
    }
    FollowService.instance
        .addFollowUserTag(normalizedTag)
        .then((value) => updateTagList());
    return true;
  }

  void updateTag(FollowUserTag followUserTag) {
    if (followUserTag.tag == '全部') {
      return;
    }
    FollowService.instance.updateFollowUserTag(followUserTag);
  }

  bool updateTagName(FollowUserTag followUserTag, String newTagName) {
    final normalizedTagName = normalizeFollowUserTagName(newTagName);
    if (normalizedTagName == null) {
      SmartDialog.showToast(
        newTagName.trim().isEmpty ? "标签名不能为空" : "标签名不能超过8个字符",
      );
      return false;
    }
    // 未操作
    if (followUserTag.tag == normalizedTagName) {
      return true;
    }
    // 避免重名
    if (hasDuplicateFollowUserTagName(
      normalizedTagName,
      tagList,
      ignoreId: followUserTag.id,
    )) {
      SmartDialog.showToast("标签名重复，修改失败");
      return false;
    }
    final FollowUserTag newTag = followUserTag.copyWith(tag: normalizedTagName);
    updateTag(newTag);
    // update item's tag when update tagName
    for (var i in newTag.userId) {
      var follow = DBService.instance.followBox.get(i);
      if (follow != null) {
        follow.tag = normalizedTagName;
        updateItem(follow);
      }
    }
    SmartDialog.showToast("标签名修改成功");
    updateTagList();
    return true;
  }

  // 调整标签顺序
  void updateTagOrder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1; // 处理索引调整
    final item = userTagList.removeAt(oldIndex);
    userTagList.insert(newIndex, item);
    tagList.value = tagList.take(3).toList();
    tagList.addAll(userTagList);
    DBService.instance.updateFollowTagOrder(userTagList);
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
