import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:uuid/uuid.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/app/controller/base_controller.dart';
import 'package:simple_live_tv_app/app/event_bus.dart';
import 'package:simple_live_tv_app/app/log.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/app/utils.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/services/current_room_service.dart';
import 'package:simple_live_tv_app/services/db_service.dart';
import 'package:simple_live_tv_app/services/kuaishou_account_service.dart';
import 'package:simple_live_tv_app/services/local_storage_service.dart';

int? followStatusForLiveState(LiveStatusState state) {
  return switch (state) {
    LiveStatusState.live => 2,
    LiveStatusState.offline => 1,
    LiveStatusState.unknown => null,
  };
}

/// 关注直播状态快照：跨进程重启复用最近一次刷新结果，
/// 避免快速重开 App 时重复全量刷新（降低风控风险）。
class FollowStatusSnapshot {
  const FollowStatusSnapshot({
    required this.completedAt,
    required this.statuses,
  });

  final DateTime completedAt;

  /// follow id -> liveStatus（0=未知 1=未开播 2=直播中）
  final Map<String, int> statuses;

  Map<String, dynamic> toJson() => {
        'completedAt': completedAt.toIso8601String(),
        'statuses': statuses,
      };

  static FollowStatusSnapshot? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final completedAt =
        DateTime.tryParse(json['completedAt']?.toString() ?? "");
    if (completedAt == null) return null;
    final raw = json['statuses'];
    if (raw is! Map) return null;
    final statuses = <String, int>{};
    raw.forEach((key, value) {
      if (key == null) return;
      final parsed = int.tryParse(value?.toString() ?? "");
      if (parsed != null) {
        statuses[key.toString()] = parsed;
      }
    });
    return FollowStatusSnapshot(
      completedAt: completedAt,
      statuses: statuses,
    );
  }

  static FollowStatusSnapshot? decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return fromJson(decoded is Map<String, dynamic> ? decoded : null);
    } catch (_) {
      return null;
    }
  }

  String encode() => jsonEncode(toJson());

  bool isFreshWithin(Duration window, {DateTime? now}) {
    final checkedAt = now ?? DateTime.now();
    if (completedAt.isAfter(checkedAt)) return false;
    return checkedAt.difference(completedAt) < window;
  }

  /// 快照是否覆盖全部关注（关注列表有增删时视为不完整）。
  bool coversAll(Iterable<FollowUser> items) {
    return items.every((item) => statuses.containsKey(item.id));
  }
}

Duration followPreviewCacheTtl(String _) => const Duration(minutes: 2);

bool isFollowPreviewMetadataStale(FollowUser item, {DateTime? now}) {
  // 缺字段的快手卡片补齐后也要等待缓存过期，避免重绘反复触发补齐。
  if (item.siteId != Constant.kKuaishou &&
      (item.roomTitle.trim().isEmpty ||
          item.roomCover.trim().isEmpty ||
          item.userName.trim().isEmpty ||
          item.face.trim().isEmpty)) {
    return true;
  }
  final updatedAt = item.previewUpdatedAt;
  if (updatedAt == null) {
    return true;
  }
  final checkedAt = now ?? DateTime.now();
  if (updatedAt.isAfter(checkedAt)) {
    return true;
  }
  return checkedAt.difference(updatedAt) >= followPreviewCacheTtl(item.siteId);
}

bool applyFollowPreviewDetail(
  FollowUser item,
  LiveRoomDetail detail, {
  DateTime? updatedAt,
}) {
  final title = item.siteId == Constant.kKuaishou
      ? KuaishouSite.followTitle(detail)
      : detail.title.trim();
  final cover = detail.cover.trim();
  final userName = detail.userName.trim();
  final avatar = detail.userAvatar.trim();
  final hasMetadata = title.isNotEmpty ||
      cover.isNotEmpty ||
      userName.isNotEmpty ||
      avatar.isNotEmpty;
  if (!hasMetadata) return false;

  if (title.isNotEmpty) item.roomTitle = title;
  if (cover.isNotEmpty) item.roomCover = cover;
  if (userName.isNotEmpty) item.userName = userName;
  if (avatar.isNotEmpty) item.face = avatar;
  item.previewUpdatedAt = updatedAt ?? DateTime.now();
  return true;
}

enum TvFollowSort { defaultOrder, followed, name, platform, live, watched }

class FollowUserService extends BasePageController<FollowUser> {
  static const Duration updateStatusCooldown = Duration(seconds: 10);
  static const Duration enterRefreshReuseWindow = Duration(minutes: 2);
  static const Duration refreshProgressCompletionHold = Duration(seconds: 2);
  static const int paginationThreshold = 400;
  static const String _refreshTaskStateStorageKey =
      LocalStorageService.kFollowRefreshTaskState;
  static const String _refreshTaskTargetsStorageKey =
      LocalStorageService.kFollowRefreshTaskTargets;
  static const String _statusSnapshotStorageKey =
      LocalStorageService.kFollowStatusSnapshot;

  static FollowUserService get instance => Get.find<FollowUserService>();

  // A newer preview, status check or room entry owns the identity update.
  final _hostRequests = Expando<Object>();

  Future<LiveStatusState> refreshXiaohongshuFollow(
    FollowUser item,
    XiaohongshuSite provider, {
    LiveRoomDetail? verifiedDetail,
  }) async {
    final request = Object();
    _hostRequests[item] = request;
    final generation = _updateGeneration;
    final oldId = item.id;
    final oldRoom = item.roomId;
    final host = item.xiaohongshuHostId;
    final session = provider.cookie;
    final box = DBService.instance.followBox;
    bool current() =>
        !isClosed &&
        provider.cookie == session &&
        generation == _updateGeneration &&
        identical(_hostRequests[item], request) &&
        identical(box.get(oldId), item) &&
        item.roomId == oldRoom;
    LiveStatusState unknown() {
      if (current()) {
        item.liveStatus.value = 0;
        item.liveCheckState.value = FollowLiveCheckState.unknown;
      }
      return LiveStatusState.unknown;
    }

    final LiveRoomDetail detail;
    try {
      detail = verifiedDetail ??
          await provider.getRoomDetail(roomId: oldRoom, hostId: host);
    } catch (_) {
      return unknown();
    }
    if (!current()) return LiveStatusState.unknown;
    final snapshot = detail.data;
    final state = detail.resolvedLiveStatus;
    if (snapshot is! XiaohongshuRoomSnapshot ||
        snapshot.roomId != detail.roomId ||
        snapshot.liveStatusState != state ||
        state == LiveStatusState.unknown) {
      return unknown();
    }
    final resolved = FollowUser.normalizedHostId(snapshot.hostId);
    if (host != null && host != resolved) return unknown();
    if (oldRoom != detail.roomId) {
      final nextId = '${Constant.kXiaohongshu}_${detail.roomId}';
      if (state != LiveStatusState.live ||
          host == null ||
          XiaohongshuSite.normalizeRoomId(detail.roomId) == null ||
          box.containsKey(nextId)) {
        return unknown();
      }
      // Write the new key before deleting the original. Retain the Hive
      // object used by the visible cards, including its tags and pin order.
      item.id = nextId;
      item.roomId = detail.roomId;
      try {
        await box.put(nextId, item);
      } catch (_) {
        item.id = oldId;
        item.roomId = oldRoom;
        return unknown();
      }
      if (identical(box.get(oldId), item)) await box.delete(oldId);
      if (!identical(box.get(nextId), item) ||
          !identical(_hostRequests[item], request)) {
        return LiveStatusState.unknown;
      }
    }
    item.xiaohongshuHostId = resolved;
    if (state == LiveStatusState.live) applyFollowPreviewDetail(item, detail);
    item.liveStatus.value = followStatusForLiveState(state)!;
    item.liveCheckState.value = FollowLiveCheckState.fresh;
    await box.put(item.id, item);
    return state;
  }

  StreamSubscription<dynamic>? subscription;
  RxList<FollowUser> allList = RxList<FollowUser>();
  RxList<FollowUser> livingList = RxList<FollowUser>();
  final Set<String> _previewRefreshingKeys = <String>{};
  var searchKeyword = "".obs;
  final selectedTag = ''.obs;
  final followSort = TvFollowSort.defaultOrder.obs;
  List<String> get availableTags =>
      (allList.expand((user) => user.tagNames).toSet().toList()..sort());
  List<FollowUser> get filteredFollowUsers => _buildDisplaySource();
  void setTagFilter(String tag) {
    selectedTag.value = tag;
    currentDisplayPage.value = 1;
    sortList();
  }

  void setFollowSort(TvFollowSort value) {
    followSort.value = value;
    currentDisplayPage.value = 1;
    sortList();
  }

  var currentDisplayPage = 1.obs;
  var totalDisplayPages = 1.obs;
  var paginationEnabled = false.obs;
  var updating = false.obs;
  var refreshProgress = const FollowRefreshProgress.idle().obs;

  Timer? updateTimer;
  Timer? _refreshProgressResetTimer;
  bool needUpdate = true;
  int _updateGeneration = 0;
  DateTime? _lastUpdateStatusStartedAt;
  DateTime? _lastEnterRefreshAt;
  DateTime? _lastRefreshCompletedAt;
  bool _enterRefreshInFlight = false;
  bool _forceNextStatusRefresh = false;

  FollowUserService() {
    pageSize = AppSettingsController.kFollowPageSizeDefault;
  }

  @override
  void onInit() {
    subscription = EventBus.instance.listen(Constant.kUpdateFollow, (p0) {
      needUpdate = false;
      refreshData(forceStatus: false);
    });

    if (list.isEmpty) {
      refreshData(forceStatus: false);
    }
    initTimer();
    super.onInit();
  }

  void initTimer() {
    updateTimer?.cancel();
    if (AppSettingsController.instance.autoUpdateFollowEnable.value) {
      updateTimer = Timer.periodic(
        Duration(
          minutes:
              AppSettingsController.instance.autoUpdateFollowDuration.value,
        ),
        (_) {
          if (updating.value) {
            Log.logPrint("上一轮仍在刷新，跳过本次自动刷新");
            return;
          }
          Log.logPrint("Update Follow Timer");
          unawaited(_startAutomaticRefresh());
        },
      );
    } else {
      updateTimer = null;
    }
  }

  Future<void> _startAutomaticRefresh() async {
    loadLocalList();
    final targets = _buildRefreshTargets(allList, includeAllNormals: true);
    if (targets.isEmpty) {
      return;
    }
    await startUpdateStatus(
      targets,
      force: false,
      scope: const FollowRefreshScope.all(automatic: true),
    );
  }

  void loadLocalList() {
    pageSize = AppSettingsController.instance.followPageSize.value;
    allList.assignAll(
      _sortFollowUsers(
        _distinctFollowUsers(DBService.instance.getFollowList()),
      ),
    );
    _restoreStatusSnapshotIfFresh();
    updateLivingList();
    sortList();
    if (allList.isEmpty) {
      updating.value = false;
    }
  }

  /// 快照仍新鲜且覆盖全部关注时，恢复上次刷新出的直播状态，
  /// 并让进页复用窗口跨进程生效（快速重开 App 不再重复刷新）。
  void _restoreStatusSnapshotIfFresh() {
    final snapshot = _loadStatusSnapshot();
    if (snapshot == null) return;
    if (!snapshot.isFreshWithin(enterRefreshReuseWindow)) return;
    if (!snapshot.coversAll(allList)) {
      Log.logPrint("关注列表与状态快照不一致，放弃复用并照常刷新");
      return;
    }
    for (final item in allList) {
      final status = snapshot.statuses[item.id];
      if (status != null && item.liveStatus.value == 0) {
        item.liveStatus.value = status;
      }
    }
    final last = _lastRefreshCompletedAt;
    if (last == null || snapshot.completedAt.isAfter(last)) {
      _lastRefreshCompletedAt = snapshot.completedAt;
    }
    Log.logPrint("已恢复 ${snapshot.statuses.length} 条关注状态快照");
  }

  void _persistStatusSnapshot() {
    try {
      final snapshot = FollowStatusSnapshot(
        completedAt: DateTime.now(),
        statuses: {
          for (final item in allList) item.id: item.liveStatus.value,
        },
      );
      unawaited(
        LocalStorageService.instance
            .setValue(_statusSnapshotStorageKey, snapshot.encode()),
      );
    } catch (e) {
      Log.logPrint("保存关注状态快照失败: $e");
    }
  }

  FollowStatusSnapshot? _loadStatusSnapshot() {
    try {
      final raw = LocalStorageService.instance
          .getValue<String>(_statusSnapshotStorageKey, "");
      return FollowStatusSnapshot.decode(raw);
    } catch (e) {
      Log.logPrint("读取关注状态快照失败: $e");
      return null;
    }
  }

  Future<void> onFollowPageEntered() async {
    await _refreshOnEnterIfNeeded(reuseRecentResult: true);
  }

  Future<void> onHomePageEntered() async {
    // 首页关注区始终尝试后台刷新；关注页仍由设置项控制。
    await _refreshOnEnterIfNeeded(
      respectSetting: false,
      reuseRecentResult: false,
    );
  }

  Future<void> _refreshOnEnterIfNeeded({
    bool respectSetting = true,
    bool reuseRecentResult = false,
  }) async {
    loadLocalList();
    final lastCompletedAt = _lastRefreshCompletedAt;
    if (reuseRecentResult &&
        lastCompletedAt != null &&
        DateTime.now().difference(lastCompletedAt) < enterRefreshReuseWindow) {
      Log.logPrint("关注页复用首页最近一次刷新结果");
      return;
    }
    final now = DateTime.now();
    final shouldRefresh = (!respectSetting ||
            AppSettingsController.instance.followRefreshOnEnter.value) &&
        allList.isNotEmpty &&
        !updating.value &&
        !_enterRefreshInFlight &&
        (_lastEnterRefreshAt == null ||
            now.difference(_lastEnterRefreshAt!) >=
                BasePageController.refreshCooldown);
    if (shouldRefresh) {
      _lastEnterRefreshAt = now;
      _enterRefreshInFlight = true;
      final refreshFuture = startUpdateStatus(
        _buildRefreshTargets(allList, includeAllNormals: true),
        force: false,
        scope: const FollowRefreshScope.all(automatic: true),
      );
      // Keep rapid route rebuilds from launching a second full refresh.
      unawaited(
        refreshFuture.whenComplete(() => _enterRefreshInFlight = false),
      );
    }
  }

  void onFollowPageExited() {
    _updateGeneration++;
    (Sites.allSites[Constant.kKuaishou]?.liveSite as KuaishouSite?)
        ?.cancelScope('kuaishou:follow-refresh');
  }

  @override
  Future refreshData({bool forceStatus = true}) async {
    pageSize = AppSettingsController.instance.followPageSize.value;
    _forceNextStatusRefresh = forceStatus;
    await super.refreshData();
  }

  @override
  Future<List<FollowUser>> getData(int page, int pageSize) async {
    if (page == 1) {
      loadLocalList();
      if (needUpdate && _forceNextStatusRefresh) {
        unawaited(
          startUpdateStatus(allList.toList(), force: _forceNextStatusRefresh),
        );
      }
      _forceNextStatusRefresh = false;
      needUpdate = true;
      if (allList.isEmpty) {
        updating.value = false;
      }
    }

    final displayList = _buildDisplaySource();
    paginationEnabled.value = displayList.length > paginationThreshold;
    if (!paginationEnabled.value) {
      currentDisplayPage.value = 1;
      totalDisplayPages.value = 1;
      return displayList;
    }

    final effectivePageSize = _effectivePageSizeFor(displayList.length);
    final pageCount = _pageCountFor(displayList.length);
    final safePage = currentDisplayPage.value.clamp(1, pageCount);
    currentDisplayPage.value = safePage;
    totalDisplayPages.value = pageCount;

    final start = (safePage - 1) * effectivePageSize;
    if (start >= displayList.length) {
      return [];
    }
    final end =
        (start + effectivePageSize).clamp(0, displayList.length).toInt();
    return displayList.sublist(start, end);
  }

  void sortList() {
    allList.assignAll(_sortFollowUsers(allList));
    final displayList = _buildDisplaySource();
    paginationEnabled.value = displayList.length > paginationThreshold;
    if (!paginationEnabled.value) {
      currentDisplayPage.value = 1;
      totalDisplayPages.value = 1;
      list.assignAll(displayList);
    } else {
      final pageCount = _pageCountFor(displayList.length);
      totalDisplayPages.value = pageCount;
      if (currentDisplayPage.value > pageCount) {
        currentDisplayPage.value = pageCount;
      }
      if (currentDisplayPage.value < 1) {
        currentDisplayPage.value = 1;
      }
      final pageSize = _effectivePageSizeFor(displayList.length);
      final start = (currentDisplayPage.value - 1) * pageSize;
      final end = (start + pageSize).clamp(0, displayList.length).toInt();
      list.assignAll(displayList.sublist(start, end));
    }
    currentPage = currentDisplayPage.value;
    canLoadMore.value = false;
    updateLivingList();
  }

  int _effectivePageSizeFor(int total) {
    if (total <= paginationThreshold) {
      return total <= 0 ? pageSize : total;
    }
    final maxPageSize = ((total / 2).floor() + 1).clamp(2, total).toInt();
    final effective = AppSettingsController.instance.followPageSize.value
        .clamp(2, maxPageSize)
        .toInt();
    if (effective != AppSettingsController.instance.followPageSize.value) {
      AppSettingsController.instance.setFollowPageSize(effective);
    }
    pageSize = effective;
    return effective;
  }

  int _pageCountFor(int total) {
    if (total <= paginationThreshold) {
      return 1;
    }
    return (total / _effectivePageSizeFor(total)).ceil().clamp(1, total);
  }

  void applyPageSizeSetting() {
    currentDisplayPage.value = 1;
    sortList();
  }

  List<FollowUser> get currentPageTargets => list.toList();

  String get currentRefreshScopeKey => "page:${currentDisplayPage.value}";

  Future<void> refreshCurrentPageStatus() async {
    await startUpdateStatus(
      paginationEnabled.value ? currentPageTargets : _buildDisplaySource(),
      force: true,
      scope: FollowRefreshScope.page(scopeKey: currentRefreshScopeKey),
    );
  }

  Future<void> refreshAllStatus() async {
    await startUpdateStatus(
      _buildRefreshTargets(allList, includeAllNormals: true),
      force: true,
      scope: const FollowRefreshScope.all(),
    );
  }

  List<FollowUser> _buildDisplaySource() {
    Iterable<FollowUser> items = allList;
    if (AppSettingsController.instance.followOnlyLive.value) {
      items = items.where((item) => item.liveStatus.value == 2);
    }
    final keyword = searchKeyword.value.trim().toLowerCase();
    if (keyword.isNotEmpty) {
      items = items.where(
        (item) => item.userName.toLowerCase().contains(keyword),
      );
    }
    final tag = selectedTag.value;
    if (tag.isNotEmpty) {
      items = items.where((item) => item.tagNames.contains(tag));
    }
    final result = _sortFollowUsers(items);
    if (followSort.value == TvFollowSort.defaultOrder) return result;
    final history = followSort.value == TvFollowSort.watched
        ? {
            for (final item in DBService.instance.getHistores())
              item.id: item.updateTime
          }
        : <String, DateTime>{};
    final textOrder = LiveTextOrder();
    result.sort((a, b) {
      if (a.inPinnedSequence != b.inPinnedSequence) {
        return a.inPinnedSequence ? -1 : 1;
      }
      if (a.inPinnedSequence) {
        final order = a.specialFollowOrder.compareTo(b.specialFollowOrder);
        if (order != 0) return order;
      }
      final order = switch (followSort.value) {
        TvFollowSort.defaultOrder => 0,
        TvFollowSort.followed => b.addTime.compareTo(a.addTime),
        TvFollowSort.name => textOrder.compare(a.userName, b.userName),
        TvFollowSort.platform => textOrder.compare(
            Sites.allSites[a.siteId]?.name ?? a.siteId,
            Sites.allSites[b.siteId]?.name ?? b.siteId),
        TvFollowSort.live => b.liveStatus.value.compareTo(a.liveStatus.value),
        TvFollowSort.watched => (history[b.id] ?? DateTime(1970))
            .compareTo(history[a.id] ?? DateTime(1970)),
      };
      return order != 0 ? order : a.id.compareTo(b.id);
    });
    return result;
  }

  void setSearchKeyword(String value) {
    searchKeyword.value = value.trim();
    currentDisplayPage.value = 1;
    sortList();
  }

  void clearSearchKeyword() {
    if (searchKeyword.value.isEmpty) {
      return;
    }
    searchKeyword.value = "";
    currentDisplayPage.value = 1;
    sortList();
  }

  void setDisplayStyle(String value) {
    AppSettingsController.instance.setFollowDisplayStyle(value);
    sortList();
  }

  void setOnlyLive(bool value) {
    AppSettingsController.instance.setFollowOnlyLive(value);
    currentDisplayPage.value = 1;
    sortList();
  }

  void setRefreshOnEnter(bool value) {
    AppSettingsController.instance.setFollowRefreshOnEnter(value);
  }

  void setShowLiveCover(bool value) {
    AppSettingsController.instance.setFollowShowLiveCover(value);
    sortList();
  }

  List<FollowUser> _buildRefreshTargets(
    Iterable<FollowUser> normalTargets, {
    bool includeAllNormals = false,
  }) {
    final specials = allList.where((item) => item.isSpecialFollow).toList();
    final normals = includeAllNormals
        ? allList.where((item) => !item.isSpecialFollow).toList()
        : normalTargets.where((item) => !item.isSpecialFollow).toList();
    return _distinctFollowUsers([
      ..._sortFollowUsers(specials),
      ..._sortFollowUsers(normals),
    ]);
  }

  _RefreshTargetPolicyResult _applyDouyinRefreshPolicy(
    List<FollowUser> orderedTargets, {
    required FollowRefreshScope scope,
    required bool hasFullDouyinCookie,
  }) {
    return _RefreshTargetPolicyResult(
      allowedTargets: orderedTargets,
      deferredTargets: const [],
      toastMessage:
          hasFullDouyinCookie ? "" : "抖音未登录时将自动降速刷新；若出现 444，会暂停并保留剩余任务供后续继续。",
    );
  }

  List<FollowUser> _distinctFollowUsers(Iterable<FollowUser> items) {
    final result = <FollowUser>[];
    final seenIds = <String>{};
    for (final item in items) {
      final siteId = item.siteId.trim();
      final roomId = item.roomId.trim();
      final uniqueId =
          siteId.isEmpty || roomId.isEmpty ? item.id.trim() : "$siteId|$roomId";
      if (seenIds.add(uniqueId)) {
        result.add(item);
      }
    }
    return result;
  }

  String _refreshTargetKey(FollowUser item) {
    final uniqueId = item.id.trim().isNotEmpty
        ? item.id.trim()
        : "${item.siteId}_${item.roomId}";
    return "${item.siteId}|${item.roomId}|$uniqueId";
  }

  bool _sameStringList(List<String> a, List<String> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  _PersistedFollowRefreshTaskState? _loadPersistedRefreshTask(String scopeKey) {
    try {
      final rawState = LocalStorageService.instance.getValue(
        _refreshTaskStateStorageKey,
        "",
      );
      final rawTargets = LocalStorageService.instance.getValue(
        _refreshTaskTargetsStorageKey,
        "",
      );
      if (rawState.isEmpty || rawTargets.isEmpty) {
        return null;
      }
      final stateMap = jsonDecode(rawState);
      final targetsMap = jsonDecode(rawTargets);
      if (stateMap is! Map || targetsMap is! Map) {
        return null;
      }
      final state = _PersistedFollowRefreshTaskState.fromMaps(
        stateMap.cast<String, dynamic>(),
        targetsMap.cast<String, dynamic>(),
      );
      if (state.scopeKey != scopeKey) {
        return null;
      }
      return state;
    } catch (e) {
      Log.w("读取关注刷新续跑状态失败: $e");
      return null;
    }
  }

  Future<void> _persistRefreshTask({
    required FollowRefreshScope scope,
    required int total,
    required List<String> orderedKeys,
    required List<String> pendingKeys,
    required int successCount,
    required int failedCount,
    required int deferredCount,
  }) async {
    if (!scope.includeAllNormals) {
      return;
    }
    final statePayload = {
      "scopeKey": scope.scopeKey,
      "total": total,
      "successCount": successCount,
      "failedCount": failedCount,
      "deferredCount": deferredCount,
      "updatedAt": DateTime.now().toIso8601String(),
    };
    final targetPayload = {
      "orderedKeys": orderedKeys,
      "pendingKeys": pendingKeys,
    };
    await LocalStorageService.instance.setValue(
      _refreshTaskStateStorageKey,
      jsonEncode(statePayload),
    );
    await LocalStorageService.instance.setValue(
      _refreshTaskTargetsStorageKey,
      jsonEncode(targetPayload),
    );
    // Fix TV多开灰屏: 频繁写入导致localstorage膨胀，compact防止文件过大
    try {
      await LocalStorageService.instance.settingsBox.compact();
    } catch (e) {
      // compact失败不影响刷新，静默忽略
    }
  }

  Future<void> _clearPersistedRefreshTask() async {
    await LocalStorageService.instance.removeValue(_refreshTaskStateStorageKey);
    await LocalStorageService.instance.removeValue(
      _refreshTaskTargetsStorageKey,
    );
  }

  void goToNextPage() {
    if (!paginationEnabled.value ||
        currentDisplayPage.value >= totalDisplayPages.value) {
      return;
    }
    currentDisplayPage.value += 1;
    sortList();
  }

  void goToPreviousPage() {
    if (!paginationEnabled.value || currentDisplayPage.value <= 1) {
      return;
    }
    currentDisplayPage.value -= 1;
    sortList();
  }

  List<FollowUser> _sortFollowUsers(Iterable<FollowUser> items) {
    return items.toList()..sort(compareFollowUsers);
  }

  int compareFollowUsers(FollowUser a, FollowUser b) =>
      FollowPin.compareFollows(a, b);

  void updateLivingList() {
    livingList.assignAll(
      _sortFollowUsers(allList.where((x) => x.liveStatus.value == 2)),
    );
  }

  int _getConcurrency(int total) {
    if (total <= 0) {
      return 1;
    }
    final manual =
        AppSettingsController.instance.effectiveUpdateFollowThreadCount;
    var concurrency = 8;
    if (manual > 0) {
      concurrency = manual.clamp(1, total).toInt();
    } else if (total <= 50) {
      concurrency = total < 2 ? total : 2;
    } else if (total <= 200) {
      concurrency = 3;
    } else {
      concurrency = 4;
    }
    return concurrency.clamp(1, total).toInt();
  }

  List<FollowUser> _buildManualDetailTargets(List<FollowUser> items) {
    final candidates = _distinctFollowUsers(
      items.where(
        (item) => item.siteId == Constant.kDouyin || item.liveStatus.value == 2,
      ),
    ).toList();
    return _deprioritizeCurrentRoom(_interleaveByPlatform(candidates));
  }

  String _detailRefreshStageLabel() => "正在补齐封面与标题";

  String _metadataFailureLabel(bool reconcileDouyinIdentity) {
    return reconcileDouyinIdentity ? "TV 关注详情补齐失败" : "TV 关注封面补齐失败";
  }

  String _metadataPhaseLogLabel(bool reconcileDouyinIdentity) {
    return reconcileDouyinIdentity ? "关注详情补齐阶段" : "关注封面补齐阶段";
  }

  String _metadataPhaseSummaryLabel(bool reconcileDouyinIdentity) {
    return reconcileDouyinIdentity ? "关注详情补齐" : "关注封面补齐";
  }

  String _metadataPhaseDetail(bool reconcileDouyinIdentity, int count) {
    final label = _metadataPhaseSummaryLabel(reconcileDouyinIdentity);
    return "$label完成 $count";
  }

  String _metadataPhaseDoneDetail(
    bool reconcileDouyinIdentity,
    int successCount,
    int failedCount,
  ) {
    final label = _metadataPhaseSummaryLabel(reconcileDouyinIdentity);
    if (failedCount <= 0) {
      return "$label完成 $successCount";
    }
    return "$label完成 $successCount  失败 $failedCount";
  }

  String _metadataPhaseLog(bool reconcileDouyinIdentity, int count) {
    final label = _metadataPhaseLogLabel(reconcileDouyinIdentity);
    return "$label开始，总数: $count";
  }

  String _metadataPhaseLogDone(
    bool reconcileDouyinIdentity,
    int successCount,
    int failedCount,
  ) {
    final label = _metadataPhaseLogLabel(reconcileDouyinIdentity);
    return "$label完成，成功: $successCount，失败: $failedCount";
  }

  String _metadataScopeStage(bool reconcileDouyinIdentity) {
    return reconcileDouyinIdentity ? _detailRefreshStageLabel() : "正在补齐预览";
  }

  int _capConcurrencyForCurrentContext(int value) {
    if (CurrentRoomService.instance.siteId.value == Constant.kDouyin) {
      return value.clamp(1, 4).toInt();
    }
    return value;
  }

  int _previewMetadataWorkerCount(List<FollowUser> orderedTargets) {
    final hasOthers = orderedTargets.any(
      (item) => item.siteId != Constant.kDouyin,
    );
    if (!hasOthers) {
      return 1;
    }
    return _capConcurrencyForCurrentContext(2);
  }

  int _detailMetadataWorkerCount(List<FollowUser> orderedTargets) {
    final hasOthers = orderedTargets.any(
      (item) => item.siteId != Constant.kDouyin,
    );
    if (!hasOthers) {
      return 1;
    }
    return _capConcurrencyForCurrentContext(2);
  }

  String _metadataStageProgressDetail(
    bool reconcileDouyinIdentity,
    int successCount,
    int failedCount,
  ) {
    if (failedCount <= 0) {
      return _metadataPhaseDetail(reconcileDouyinIdentity, successCount);
    }
    return _metadataPhaseDoneDetail(
      reconcileDouyinIdentity,
      successCount,
      failedCount,
    );
  }

  bool _shouldRefreshMetadataProgress(String? progressScopeKey) {
    return progressScopeKey != null && progressScopeKey.isNotEmpty;
  }

  int _normalizedMetadataCurrent(int current, int total) {
    return current.clamp(0, total).toInt();
  }

  int _normalizedMetadataTotal(int total) {
    return total < 0 ? 0 : total;
  }

  int _normalizedMetadataFailed(int failedCount) {
    return failedCount < 0 ? 0 : failedCount;
  }

  int _normalizedMetadataSuccess(int successCount) {
    return successCount < 0 ? 0 : successCount;
  }

  int _normalizedMetadataSkipped(int skippedCount) {
    return skippedCount < 0 ? 0 : skippedCount;
  }

  void _setMetadataRefreshProgress({
    required bool reconcileDouyinIdentity,
    required bool automatic,
    required String? progressScopeKey,
    required int current,
    required int total,
    required int successCount,
    required int failedCount,
    bool completed = false,
  }) {
    if (!_shouldRefreshMetadataProgress(progressScopeKey)) {
      return;
    }
    final normalizedTotal = _normalizedMetadataTotal(total);
    _setRefreshProgress(
      active: !completed,
      automatic: automatic,
      scopeKey: progressScopeKey!,
      stage: _metadataScopeStage(reconcileDouyinIdentity),
      current: _normalizedMetadataCurrent(current, normalizedTotal),
      total: normalizedTotal,
      successCount: _normalizedMetadataSuccess(successCount),
      failedCount: _normalizedMetadataFailed(failedCount),
      skippedCount: _normalizedMetadataSkipped(0),
      completed: completed,
      detail: _metadataStageProgressDetail(
        reconcileDouyinIdentity,
        successCount,
        failedCount,
      ),
    );
  }

  int _metadataWorkerCount(
    List<FollowUser> orderedTargets, {
    required bool reconcileDouyinIdentity,
  }) {
    final manual =
        AppSettingsController.instance.effectiveUpdateFollowThreadCount;
    if (manual > 0) {
      return _capConcurrencyForCurrentContext(
        manual.clamp(1, orderedTargets.length).toInt(),
      );
    }
    return reconcileDouyinIdentity
        ? _detailMetadataWorkerCount(orderedTargets)
        : _previewMetadataWorkerCount(orderedTargets);
  }

  String _getConcurrencyMode() {
    final manual =
        AppSettingsController.instance.effectiveUpdateFollowThreadCount;
    return manual > 0 ? "手动($manual)" : "自动";
  }

  List<FollowUser> _interleaveByPlatform(List<FollowUser> items) {
    final grouped = <String, Queue<FollowUser>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.siteId, () => Queue<FollowUser>()).add(item);
    }

    final result = <FollowUser>[];
    while (grouped.values.any((queue) => queue.isNotEmpty)) {
      for (final queue in grouped.values) {
        if (queue.isNotEmpty) {
          result.add(queue.removeFirst());
        }
      }
    }
    return result;
  }

  List<FollowUser> _deprioritizeCurrentRoom(List<FollowUser> items) {
    final currentKey = CurrentRoomService.instance.currentKey;
    if (currentKey.isEmpty) {
      return items;
    }
    final currentItems = <FollowUser>[];
    final others = <FollowUser>[];
    for (final item in items) {
      final itemKey = "${item.siteId}_${item.roomId}";
      if (itemKey == currentKey) {
        currentItems.add(item);
      } else {
        others.add(item);
      }
    }
    return [...others, ...currentItems];
  }

  Future<void> startUpdateStatus(
    List<FollowUser> followList, {
    bool force = false,
    FollowRefreshScope? scope,
  }) async {
    final resolvedScope = scope ?? FollowRefreshScope.all(automatic: !force);
    final now = DateTime.now();
    final lastStartedAt = _lastUpdateStatusStartedAt;
    if (!force &&
        lastStartedAt != null &&
        now.difference(lastStartedAt) < updateStatusCooldown) {
      Log.logPrint("关注状态刷新过于频繁，已跳过本次网络刷新");
      updating.value = false;
      _resetRefreshProgress();
      sortList();
      return;
    }

    if (!force &&
        updating.value &&
        refreshProgress.value.active &&
        refreshProgress.value.scopeKey == resolvedScope.scopeKey &&
        !refreshProgress.value.completed) {
      Log.logPrint("同一刷新任务仍在进行，复用当前进度: ${resolvedScope.scopeKey}");
      return;
    }

    _lastUpdateStatusStartedAt = now;
    final generation = ++_updateGeneration;
    final automatic = resolvedScope.automatic;
    _cancelRefreshProgressReset();
    if (updating.value) {
      Log.logPrint("已有关注状态刷新任务，旧任务会被新任务替换");
    }
    updating.value = true;
    _setRefreshProgress(
      active: true,
      automatic: automatic,
      scopeKey: resolvedScope.scopeKey,
      stage: resolvedScope.stage,
      current: 0,
      total: followList.length,
    );

    try {
      if (followList.isEmpty) {
        sortList();
        return;
      }

      final concurrency = _getConcurrency(followList.length);
      final hasFullDouyinCookie = DouyinCookieHelper.hasFullCookie(
        (Sites.allSites[Constant.kDouyin]?.liveSite as DouyinSite?)?.cookie ??
            "",
      );
      Log.logPrint(
        "开始更新关注状态，并发数: $concurrency，模式: ${_getConcurrencyMode()}，总数: ${followList.length}，"
        "scope=${resolvedScope.scopeKey} fullDouyinCookie=$hasFullDouyinCookie",
      );

      final orderedTargets = _deprioritizeCurrentRoom(
        _interleaveByPlatform(followList),
      );
      final filteredTargets = _applyDouyinRefreshPolicy(
        orderedTargets,
        scope: resolvedScope,
        hasFullDouyinCookie: hasFullDouyinCookie,
      );
      final allowedTargets = filteredTargets.allowedTargets;
      for (final item in allowedTargets.where(
        (item) => item.siteId == Constant.kKuaishou,
      )) {
        item.liveCheckState.value = FollowLiveCheckState.refreshing;
      }
      final orderedAllowedKeys = allowedTargets.map(_refreshTargetKey).toList();
      final targetByKey = <String, FollowUser>{
        for (final item in allowedTargets) _refreshTargetKey(item): item,
      };
      final persistedTask = _loadPersistedRefreshTask(resolvedScope.scopeKey);
      final resumeTask = resolvedScope.includeAllNormals &&
          persistedTask != null &&
          _sameStringList(persistedTask.orderedKeys, orderedAllowedKeys) &&
          persistedTask.pendingKeys.isNotEmpty;
      final pendingKeys = resumeTask
          ? persistedTask.pendingKeys
              .where(targetByKey.containsKey)
              .toList(growable: true)
          : orderedAllowedKeys.toList(growable: true);
      final taskQueue = Queue<FollowUser>.from(
        pendingKeys.map((key) => targetByKey[key]).whereType<FollowUser>(),
      );
      final douyinTargetCount = filteredTargets.allowedTargets
          .where((item) => item.siteId == Constant.kDouyin)
          .length;
      final douyinLimiter = douyinTargetCount > 0
          ? DouyinFollowRefreshLimiter.forTargetCount(douyinTargetCount)
          : null;
      final resumedSuccessCount = persistedTask?.successCount ?? 0;
      final resumedFailedCount = persistedTask?.failedCount ?? 0;
      var completed = resumeTask ? resumedSuccessCount + resumedFailedCount : 0;
      var successCount = resumeTask ? resumedSuccessCount : 0;
      var failedCount = resumeTask ? resumedFailedCount : 0;
      var deferredCount = filteredTargets.deferredTargets.length;
      var limitedCount = 0;
      var pausedForResume = false;

      if (resolvedScope.includeAllNormals) {
        unawaited(
          _persistRefreshTask(
            scope: resolvedScope,
            total: followList.length,
            orderedKeys: orderedAllowedKeys,
            pendingKeys: pendingKeys,
            successCount: successCount,
            failedCount: failedCount,
            deferredCount: deferredCount,
          ),
        );
      }

      if (filteredTargets.deferredTargets.isNotEmpty) {
        Log.w(
          "抖音全量刷新受限：scope=${resolvedScope.scopeKey} deferred=$deferredCount "
          "allowedDouyin=$douyinTargetCount requiresFullCookie=true",
        );
        if (filteredTargets.toastMessage.isNotEmpty) {
          SmartDialog.showToast(filteredTargets.toastMessage);
        }
      }
      if (resumeTask) {
        Log.logPrint(
          "继续上次未完成的全量关注刷新：scope=${resolvedScope.scopeKey} remaining=$pendingKeys.length",
        );
      }

      void updateProgress({required bool active, required bool done}) {
        final detail = [
          "成功 $successCount",
          if (failedCount > 0) "失败 $failedCount",
          if (deferredCount > 0) "待续跑 $deferredCount",
        ].join("  ");
        _setRefreshProgress(
          active: active,
          automatic: automatic,
          scopeKey: resolvedScope.scopeKey,
          stage: resolvedScope.stage,
          current: completed,
          total: followList.length,
          successCount: successCount,
          failedCount: failedCount,
          deferredCount: deferredCount,
          detail: detail,
          completed: done,
        );
      }

      updateProgress(active: true, done: false);

      Future<void> worker(int workerIndex) async {
        while (taskQueue.isNotEmpty) {
          if (generation != _updateGeneration || pausedForResume) {
            return;
          }
          final item = taskQueue.removeFirst();
          final result = await _updateLiveStatus(
            item,
            generation: generation,
            douyinLimiter: douyinLimiter,
            workerIndex: workerIndex,
            forceNetwork: force,
          );
          if (generation != _updateGeneration) {
            return;
          }
          if (result.limited) {
            limitedCount++;
          }
          final targetKey = _refreshTargetKey(item);
          if (result.restartWithFallback) {
            taskQueue.addFirst(item);
            item.liveCheckState.value = FollowLiveCheckState.refreshing;
            updateProgress(active: true, done: false);
            continue;
          }
          if (!result.keepPending) {
            pendingKeys.remove(targetKey);
          }
          switch (result.outcome) {
            case _FollowRefreshItemOutcome.success:
              successCount++;
              completed++;
              break;
            case _FollowRefreshItemOutcome.failed:
              failedCount++;
              completed++;
              break;
            case _FollowRefreshItemOutcome.deferred:
            case _FollowRefreshItemOutcome.skipped:
              break;
          }
          if (result.pauseRemaining) {
            pausedForResume = true;
            for (final key in pendingKeys) {
              final pendingItem = targetByKey[key];
              if (pendingItem?.siteId == Constant.kKuaishou) {
                pendingItem!.liveCheckState.value =
                    FollowLiveCheckState.limited;
              }
            }
            deferredCount =
                filteredTargets.deferredTargets.length + pendingKeys.length;
          }
          if (resolvedScope.includeAllNormals) {
            unawaited(
              _persistRefreshTask(
                scope: resolvedScope,
                total: followList.length,
                orderedKeys: orderedAllowedKeys,
                pendingKeys: pendingKeys,
                successCount: successCount,
                failedCount: failedCount,
                deferredCount: deferredCount,
              ),
            );
          }
          updateProgress(active: true, done: false);
        }
      }

      final workers = <Future<void>>[];
      for (var i = 0; i < concurrency; i++) {
        workers.add(worker(i));
      }
      await Future.wait(workers);

      if (generation != _updateGeneration) {
        return;
      }
      sortList();
      if (douyinLimiter != null) {
        final summary = douyinLimiter.finish(douyinTargetCount);
        Log.logPrint(
          "抖音关注刷新总结 scope=${resolvedScope.scopeKey} target=${summary.targetCount} "
          "startConcurrency=${summary.initialConcurrency} "
          "startInterval=${summary.initialInterval.inMilliseconds}ms "
          "finalInterval=${summary.finalInterval.inMilliseconds}ms "
          "success=${summary.successCount} limited=${summary.limitedCount} "
          "cooldown=${summary.cooledDown} elapsed=${summary.elapsed.inMilliseconds}ms "
          "failed=$failedCount deferred=$deferredCount limitedObserved=$limitedCount",
        );
      }
      if (pendingKeys.isNotEmpty) {
        deferredCount =
            filteredTargets.deferredTargets.length + pendingKeys.length;
      }
      updateProgress(active: false, done: true);
      if (resolvedScope.includeAllNormals) {
        if (pendingKeys.isEmpty) {
          await _clearPersistedRefreshTask();
        } else {
          await _persistRefreshTask(
            scope: resolvedScope,
            total: followList.length,
            orderedKeys: orderedAllowedKeys,
            pendingKeys: pendingKeys,
            successCount: successCount,
            failedCount: failedCount,
            deferredCount: deferredCount,
          );
        }
      }
      if (!automatic && generation == _updateGeneration) {
        final detailTargets = _buildManualDetailTargets(followList);
        if (detailTargets.isNotEmpty) {
          Log.logPrint(
            "${_metadataPhaseLog(true, detailTargets.length)}，scope=${resolvedScope.scopeKey}",
          );
          await _refreshMetadataTargets(
            detailTargets,
            reconcileDouyinIdentity: true,
            progressScopeKey: resolvedScope.scopeKey,
            automatic: automatic,
            forceNetwork: force,
          );
        }
      }
    } finally {
      if (generation == _updateGeneration) {
        _lastRefreshCompletedAt = DateTime.now();
        updating.value = false;
        _finishRefreshProgressLifecycle(generation);
        // 仅全量刷新范围才落盘快照；单页刷新不能代表全部关注的状态。
        if (resolvedScope.includeAllNormals) {
          _persistStatusSnapshot();
        }
      }
    }
  }

  void _setRefreshProgress({
    required bool active,
    required bool automatic,
    required String scopeKey,
    required String stage,
    required int current,
    required int total,
    int successCount = 0,
    int failedCount = 0,
    int deferredCount = 0,
    int skippedCount = 0,
    bool completed = false,
    bool background = false,
    String detail = "",
  }) {
    refreshProgress.value = FollowRefreshProgress(
      active: active,
      automatic: automatic,
      scopeKey: scopeKey,
      stage: stage,
      current: current.clamp(0, total).toInt(),
      total: total,
      successCount: successCount,
      failedCount: failedCount,
      deferredCount: deferredCount,
      skippedCount: skippedCount,
      completed: completed,
      background: background,
      detail: detail,
    );
  }

  void _resetRefreshProgress() {
    _cancelRefreshProgressReset();
    refreshProgress.value = const FollowRefreshProgress.idle();
  }

  void _cancelRefreshProgressReset() {
    _refreshProgressResetTimer?.cancel();
    _refreshProgressResetTimer = null;
  }

  void _finishRefreshProgressLifecycle(int generation) {
    if (refreshProgress.value.completed) {
      _scheduleRefreshProgressReset(generation);
      return;
    }
    _resetRefreshProgress();
  }

  void _scheduleRefreshProgressReset(int generation) {
    _cancelRefreshProgressReset();
    _refreshProgressResetTimer = Timer(refreshProgressCompletionHold, () {
      if (generation != _updateGeneration) {
        return;
      }
      if (updating.value || !refreshProgress.value.completed) {
        return;
      }
      _resetRefreshProgress();
    });
  }

  Future<_FollowRefreshItemResult> _updateLiveStatus(
    FollowUser item, {
    int? generation,
    DouyinFollowRefreshLimiter? douyinLimiter,
    int workerIndex = 0,
    bool forceNetwork = false,
  }) async {
    String? attemptedKuaishouSession;
    item.liveCheckState.value = FollowLiveCheckState.refreshing;
    try {
      if (item.siteId == Constant.kDouyin && douyinLimiter != null) {
        await douyinLimiter.beforeRequest(workerIndex);
      }
      final site = Sites.allSites[item.siteId]!;
      if (item.siteId == Constant.kKuaishou && site.liveSite is KuaishouSite) {
        attemptedKuaishouSession =
            (site.liveSite as KuaishouSite).activeAccountSessionKey;
      }
      final provider = site.liveSite;
      LiveRoomDetail? preview;
      final LiveStatusState liveState;
      if (provider is XiaohongshuSite) {
        final state = await refreshXiaohongshuFollow(item, provider);
        return _FollowRefreshItemResult(state == LiveStatusState.unknown
            ? _FollowRefreshItemOutcome.deferred
            : _FollowRefreshItemOutcome.success);
      }
      if (provider is KuaishouSite) {
        preview = await KuaishouRequestTrace.run(
          KuaishouRequestSource.followStatus,
          () => provider.getFollowRoomDetail(roomId: item.roomId),
          scopeId: 'kuaishou:follow-refresh',
          forceNetwork: forceNetwork,
        );
        liveState = preview?.resolvedLiveStatus ?? LiveStatusState.unknown;
      } else {
        liveState = await provider.getLiveStatusState(roomId: item.roomId);
      }
      if (generation != null && generation != _updateGeneration) {
        return const _FollowRefreshItemResult(
            _FollowRefreshItemOutcome.deferred);
      }
      final nextStatus = followStatusForLiveState(liveState);
      if (nextStatus == null) {
        if (item.siteId != Constant.kKuaishou) item.liveStatus.value = 0;
        item.liveCheckState.value =
            provider is KuaishouSite && provider.coordinator.inCooldown
                ? FollowLiveCheckState.limited
                : FollowLiveCheckState.unknown;
        return const _FollowRefreshItemResult(
          _FollowRefreshItemOutcome.deferred,
        );
      }
      if (item.siteId == Constant.kDouyin && douyinLimiter != null) {
        douyinLimiter.onSuccess();
      }
      if (preview != null && nextStatus == 2) {
        applyFollowPreviewDetail(item, preview);
        // 公开页缺少标题或封面时，允许可见卡片继续按需补齐。
        if (preview.title.isEmpty ||
            preview.cover.isEmpty ||
            item.userName.trim().isEmpty ||
            item.face.trim().isEmpty) {
          item.previewUpdatedAt = null;
        }
      }
      item.liveStatus.value = nextStatus;
      item.liveCheckState.value = FollowLiveCheckState.fresh;
      await DBService.instance.addFollow(item);
      return const _FollowRefreshItemResult(_FollowRefreshItemOutcome.success);
    } catch (e) {
      if (generation != null && generation != _updateGeneration) {
        return const _FollowRefreshItemResult(
          _FollowRefreshItemOutcome.deferred,
        );
      }
      var limited = false;
      if (_isDouyinLimited(item, e)) {
        limited = true;
        if (douyinLimiter != null) {
          douyinLimiter.onLimited();
          _handleDouyinLimited();
        } else {
          _handleDouyinLimited();
        }
      }
      final kuaishouFailureStatus = _kuaishouBatchFailureStatus(item, e);
      if (kuaishouFailureStatus != null) {
        limited = true;
        var switched = false;
        if (Get.isRegistered<KuaishouAccountService>() &&
            attemptedKuaishouSession != null) {
          final accounts = KuaishouAccountService.instance;
          if (kuaishouFailureStatus == 0) {
            final activeKey = accounts.activeSession?.slot.name;
            switched =
                activeKey != null && activeKey != attemptedKuaishouSession;
          } else {
            switched = accounts.failoverFollowBatch(
              attemptedSessionKey: attemptedKuaishouSession,
              statusCode: kuaishouFailureStatus,
            );
          }
        }
        item.liveCheckState.value = FollowLiveCheckState.limited;
        return _FollowRefreshItemResult(
          _FollowRefreshItemOutcome.deferred,
          limited: true,
          keepPending: true,
          pauseRemaining: !switched,
          restartWithFallback: switched,
        );
      }
      Log.logPrint(e);
      if (limited) {
        item.liveStatus.value = 0;
        item.liveCheckState.value = FollowLiveCheckState.limited;
        return const _FollowRefreshItemResult(
          _FollowRefreshItemOutcome.deferred,
          limited: true,
          keepPending: true,
          pauseRemaining: true,
        );
      }
      if (item.siteId != Constant.kKuaishou) item.liveStatus.value = 0;
      item.liveCheckState.value = FollowLiveCheckState.unknown;
      return _FollowRefreshItemResult(
        _FollowRefreshItemOutcome.failed,
        limited: limited,
      );
    }
  }

  int? _kuaishouBatchFailureStatus(FollowUser item, Object error) {
    if (item.siteId != Constant.kKuaishou) return null;
    if (error is KuaishouCooldownError) return 0;
    if (error is! CoreError) return null;
    return switch (error.statusCode) {
      401 || 403 || 429 => error.statusCode,
      _ => null,
    };
  }

  Future<void> _reconcileDouyinFollowIdentity(
    FollowUser item,
    dynamic liveSite, {
    required int? generation,
    LiveRoomDetail? detail,
  }) async {
    final resolvedDetail =
        detail ?? await liveSite.getRoomDetail(roomId: item.roomId);
    if (generation != null && generation != _updateGeneration) {
      return;
    }
    final resolvedRoomId = resolvedDetail.roomId.trim();
    if (resolvedRoomId.isNotEmpty && resolvedRoomId != item.roomId) {
      final oldId = item.id;
      final newId = "${item.siteId}_$resolvedRoomId";
      await DBService.instance.deleteFollow(oldId);
      item.id = newId;
      item.roomId = resolvedRoomId;
    }
    applyFollowPreviewDetail(item, resolvedDetail);
    item.liveStatus.value = resolvedDetail.status ? 2 : 1;
    await DBService.instance.addFollow(item);
  }

  Future<void> syncKuaishouFollow(LiveRoomDetail detail) async {
    if (detail.resolvedLiveStatus != LiveStatusState.live) return;
    final item = DBService.instance.followBox
        .get('${Constant.kKuaishou}_${detail.roomId}');
    if (item == null) return;
    applyFollowPreviewDetail(item, detail);
    item.liveStatus.value = 2;
    item.liveCheckState.value = FollowLiveCheckState.fresh;
    await DBService.instance.addFollow(item);
    sortList();
  }

  List<FollowUser> _buildPreviewTargets(
    Iterable<FollowUser> items, {
    bool force = false,
  }) {
    return _sortFollowUsers(
      _distinctFollowUsers(
        items.where((item) {
          if (item.liveStatus.value != 2) {
            return false;
          }
          final targetKey = _refreshTargetKey(item);
          if (_previewRefreshingKeys.contains(targetKey)) {
            return false;
          }
          if (force) {
            return true;
          }
          return isFollowPreviewMetadataStale(item);
        }),
      ),
    );
  }

  Future<void> refreshVisiblePreviews(
    Iterable<FollowUser> items, {
    bool force = false,
  }) async {
    final targets = _buildPreviewTargets(items, force: force);
    if (targets.isEmpty) {
      return;
    }
    final keys = targets.map(_refreshTargetKey).toList(growable: false);
    _previewRefreshingKeys.addAll(keys);
    try {
      await _refreshMetadataTargets(targets, reconcileDouyinIdentity: false);
    } finally {
      _previewRefreshingKeys.removeAll(keys);
    }
  }

  Future<FollowUser> resolveFollowBeforeEnter(FollowUser item) async {
    if (item.siteId != Constant.kDouyin) {
      return item;
    }
    await _refreshMetadataTargets([item], reconcileDouyinIdentity: true);
    return item;
  }

  Future<void> _refreshMetadataTargets(
    List<FollowUser> targets, {
    required bool reconcileDouyinIdentity,
    String? progressScopeKey,
    bool automatic = false,
    bool forceNetwork = false,
  }) async {
    final orderedTargets = _sortFollowUsers(_distinctFollowUsers(targets));
    if (orderedTargets.isEmpty) {
      return;
    }
    final generation = _updateGeneration;
    var changed = false;
    var completed = 0;
    var successCount = 0;
    var failedCount = 0;
    void updateMetadataProgress({required bool done}) {
      _setMetadataRefreshProgress(
        reconcileDouyinIdentity: reconcileDouyinIdentity,
        automatic: automatic,
        progressScopeKey: progressScopeKey,
        current: completed,
        total: orderedTargets.length,
        successCount: successCount,
        failedCount: failedCount,
        completed: done,
      );
    }

    updateMetadataProgress(done: false);

    Future<void> worker(Queue<FollowUser> queue) async {
      while (queue.isNotEmpty) {
        if (generation != _updateGeneration) {
          return;
        }
        final item = queue.removeFirst();
        try {
          final site = Sites.allSites[item.siteId]!;
          // 快手详情补齐与状态刷新共用同一 scope，便于页面退出时统一取消。
          final provider = site.liveSite;
          if (provider is XiaohongshuSite) {
            final state = await refreshXiaohongshuFollow(item, provider);
            if (state == LiveStatusState.unknown) {
              failedCount++;
            } else {
              successCount++;
            }
            changed = true;
            completed++;
            updateMetadataProgress(done: false);
            continue;
          }
          final detail = item.siteId == Constant.kKuaishou
              ? await KuaishouRequestTrace.run(
                  KuaishouRequestSource.followStatus,
                  () => provider is KuaishouSite
                      ? provider.getFollowRoomDetail(
                          roomId: item.roomId, supplement: true)
                      : provider.getRoomDetail(roomId: item.roomId),
                  scopeId: 'kuaishou:follow-refresh',
                  forceNetwork: forceNetwork,
                )
              : await site.liveSite.getRoomDetail(roomId: item.roomId);
          if (detail == null ||
              (provider is KuaishouSite &&
                  detail.resolvedLiveStatus != LiveStatusState.live)) {
            throw CoreError('快手未返回有效直播预览');
          }
          if (generation != _updateGeneration) {
            return;
          }
          if (reconcileDouyinIdentity && item.siteId == Constant.kDouyin) {
            await _reconcileDouyinFollowIdentity(
              item,
              site.liveSite,
              generation: generation,
              detail: detail,
            );
            changed = true;
            successCount++;
            completed++;
            updateMetadataProgress(done: false);
            continue;
          }
          changed = applyFollowPreviewDetail(item, detail) || changed;
          await DBService.instance.addFollow(item);
          successCount++;
        } catch (e) {
          failedCount++;
          Log.logPrint(
            "${_metadataFailureLabel(reconcileDouyinIdentity)}(${item.siteId}/${item.roomId}): $e",
          );
        }
        completed++;
        updateMetadataProgress(done: false);
      }
    }

    final douyinQueue = Queue<FollowUser>.from(
      orderedTargets.where((item) => item.siteId == Constant.kDouyin),
    );
    final otherQueue = Queue<FollowUser>.from(
      orderedTargets.where((item) => item.siteId != Constant.kDouyin),
    );
    final futures = <Future<void>>[];
    if (douyinQueue.isNotEmpty) {
      futures.add(worker(douyinQueue));
    }
    if (otherQueue.isNotEmpty) {
      final workerCount = _metadataWorkerCount(
        orderedTargets,
        reconcileDouyinIdentity: reconcileDouyinIdentity,
      );
      futures.addAll(List.generate(workerCount, (_) => worker(otherQueue)));
    }
    await Future.wait(futures);
    if (generation != _updateGeneration) {
      return;
    }
    updateMetadataProgress(done: true);
    Log.logPrint(
      _metadataPhaseLogDone(reconcileDouyinIdentity, successCount, failedCount),
    );
    if (changed) {
      sortList();
    }
  }

  bool _isDouyinLimited(FollowUser item, Object error) {
    return item.siteId == Constant.kDouyin &&
        error is CoreError &&
        error.statusCode == 444;
  }

  void _handleDouyinLimited() {
    Log.w("抖音访问受限，已自动降速并继续刷新当前任务");
  }

  Future<bool> removeItem(FollowUser item, {bool refresh = true}) async {
    final result = await Utils.showAlertDialog(
      "确定要取消关注 ${item.userName} 吗?",
      title: "取消关注",
    );
    if (!result) {
      return false;
    }
    await DBService.instance.followBox.delete(item.id);
    if (refresh) {
      await refreshData(forceStatus: false);
    } else {
      allList.remove(item);
      sortList();
    }
    return true;
  }

  Future<void> editFollowTags(Iterable<FollowUser> items,
      {Iterable<String> add = const [],
      Iterable<String> remove = const []}) async {
    final users = items.toList();
    for (final user in users) {
      user.tags = user.tags
        ..edit(token: const Uuid().v4, add: add, remove: remove);
    }
    await DBService.instance.addFollows(users);

    sortList();
  }

  Future<void> batchUnfollow(Iterable<FollowUser> items) async {
    final ids = items.map((e) => e.id).toSet();
    await DBService.instance.followBox.deleteAll(ids);
    allList.removeWhere((user) => ids.contains(user.id));

    sortList();
  }

  Future<void> batchSpecial(Iterable<FollowUser> items, bool enabled) async {
    final users = items.where((e) => e.isSpecialFollow != enabled).toList();
    if (users.isEmpty) return;

    for (final user in users) {
      user.setSpecialFollow(enabled, allList);
    }
    await DBService.instance.addFollows(users);
    sortList();
  }

  Future<void> toggleSpecialFollow(FollowUser item) async {
    item.setSpecialFollow(!item.isSpecialFollow, allList);
    await DBService.instance.addFollow(item);
    sortList();
    SmartDialog.showToast(
      item.isSpecialFollow ? "已设为特别关注" : "已取消特别关注",
    );
  }

  List<FollowUser> get pinnedFollowList => FollowPin.sequence(allList);

  Future<void> setPinnedFollow(FollowUser item, bool enabled) async {
    if (item.inPinnedSequence == enabled) return;
    item.setPinned(enabled, allList);
    await DBService.instance.addFollow(item);
    sortList();
  }

  Future<void> movePinnedFollow(FollowUser item, int offset) async {
    final changed = FollowPin.move(allList, item, offset);
    if (changed.isEmpty) return;
    await DBService.instance.addFollows(changed);
    sortList();
  }

  @override
  void onClose() {
    _updateGeneration++;
    (Sites.allSites[Constant.kKuaishou]?.liveSite as KuaishouSite?)
        ?.cancelScope('kuaishou:follow-refresh');
    updating.value = false;
    _cancelRefreshProgressReset();
    _resetRefreshProgress();
    updateTimer?.cancel();
    subscription?.cancel();
    super.onClose();
  }
}

enum _FollowRefreshItemOutcome { success, failed, deferred, skipped }

class _FollowRefreshItemResult {
  final _FollowRefreshItemOutcome outcome;
  final bool limited;
  final bool keepPending;
  final bool pauseRemaining;
  final bool restartWithFallback;

  const _FollowRefreshItemResult(
    this.outcome, {
    this.limited = false,
    this.keepPending = false,
    this.pauseRemaining = false,
    this.restartWithFallback = false,
  });
}

class _RefreshTargetPolicyResult {
  final List<FollowUser> allowedTargets;
  final List<FollowUser> deferredTargets;
  final String toastMessage;

  const _RefreshTargetPolicyResult({
    required this.allowedTargets,
    required this.deferredTargets,
    this.toastMessage = "",
  });
}

class _PersistedFollowRefreshTaskState {
  final String scopeKey;
  final int total;
  final int successCount;
  final int failedCount;
  final int deferredCount;
  final List<String> orderedKeys;
  final List<String> pendingKeys;

  const _PersistedFollowRefreshTaskState({
    required this.scopeKey,
    required this.total,
    required this.successCount,
    required this.failedCount,
    required this.deferredCount,
    required this.orderedKeys,
    required this.pendingKeys,
  });

  factory _PersistedFollowRefreshTaskState.fromMaps(
    Map<String, dynamic> state,
    Map<String, dynamic> targets,
  ) {
    List<String> readList(dynamic value) {
      if (value is! List) {
        return const [];
      }
      return value.map((item) => item.toString()).toList();
    }

    return _PersistedFollowRefreshTaskState(
      scopeKey: state["scopeKey"]?.toString() ?? "",
      total: (state["total"] as num?)?.toInt() ?? 0,
      successCount: (state["successCount"] as num?)?.toInt() ?? 0,
      failedCount: (state["failedCount"] as num?)?.toInt() ?? 0,
      deferredCount: (state["deferredCount"] as num?)?.toInt() ?? 0,
      orderedKeys: readList(targets["orderedKeys"]),
      pendingKeys: readList(targets["pendingKeys"]),
    );
  }
}

class DouyinFollowRefreshLimiter {
  final int initialConcurrency;
  final Duration initialInterval;
  Duration _currentInterval;
  final Stopwatch _stopwatch = Stopwatch()..start();
  Future<void> _gate = Future.value();
  DateTime? _lastRequestAt;
  int _successCount = 0;
  int _limitedCount = 0;
  bool _cooledDown = false;

  DouyinFollowRefreshLimiter._({
    required this.initialConcurrency,
    required this.initialInterval,
  }) : _currentInterval = initialInterval;

  factory DouyinFollowRefreshLimiter.forTargetCount(int targetCount) {
    if (targetCount <= 20) {
      return DouyinFollowRefreshLimiter._(
        initialConcurrency: targetCount.clamp(1, 4).toInt(),
        initialInterval: const Duration(milliseconds: 220),
      );
    }
    if (targetCount <= 100) {
      return DouyinFollowRefreshLimiter._(
        initialConcurrency: 4,
        initialInterval: const Duration(milliseconds: 360),
      );
    }
    return DouyinFollowRefreshLimiter._(
      initialConcurrency: 4,
      initialInterval: const Duration(milliseconds: 520),
    );
  }

  Future<void> beforeRequest(int workerIndex) {
    final next = _gate.then((_) async {
      final lastRequestAt = _lastRequestAt;
      if (lastRequestAt != null) {
        final elapsed = DateTime.now().difference(lastRequestAt);
        if (elapsed < _currentInterval) {
          await Future.delayed(_currentInterval - elapsed);
        }
      }
      _lastRequestAt = DateTime.now();
    });
    _gate = next.catchError((_) {});
    return next;
  }

  void onSuccess() {
    _successCount++;
  }

  void onLimited() {
    _limitedCount++;
    _cooledDown = true;
    final nextMs = (_currentInterval.inMilliseconds * 1.8).round();
    _currentInterval = Duration(milliseconds: nextMs.clamp(600, 2600).toInt());
  }

  DouyinFollowRefreshSummary finish(int targetCount) {
    _stopwatch.stop();
    return DouyinFollowRefreshSummary(
      targetCount: targetCount,
      initialConcurrency: initialConcurrency,
      initialInterval: initialInterval,
      finalInterval: _currentInterval,
      successCount: _successCount,
      limitedCount: _limitedCount,
      cooledDown: _cooledDown,
      elapsed: _stopwatch.elapsed,
    );
  }
}

class DouyinFollowRefreshSummary {
  final int targetCount;
  final int initialConcurrency;
  final Duration initialInterval;
  final Duration finalInterval;
  final int successCount;
  final int limitedCount;
  final bool cooledDown;
  final Duration elapsed;

  const DouyinFollowRefreshSummary({
    required this.targetCount,
    required this.initialConcurrency,
    required this.initialInterval,
    required this.finalInterval,
    required this.successCount,
    required this.limitedCount,
    required this.cooledDown,
    required this.elapsed,
  });
}
