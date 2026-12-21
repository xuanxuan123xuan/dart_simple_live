import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/xiaohongshu_host_id.dart';
import 'package:uuid/uuid.dart';
import 'package:collection/collection.dart';

class DBService extends GetxService {
  static DBService get instance => Get.find<DBService>();
  late Box<History> historyBox;
  late Box<FollowUser> followBox;
  late Box<FollowUserTag> tagBox;
  final Uuid uuid = const Uuid();
  Future<void> _xiaohongshuHistoryQueue = Future<void>.value();

  Future init() async {
    historyBox = await Hive.openBox("History");
    followBox = await Hive.openBox("FollowUser");
    tagBox = await Hive.openBox("FollowUserTag");
    await migrateFollowTagOrder();
    await rebuildFollowTagMemberships();
  }

  // 旧版本用数字键保存顺序，改名等后续操作又写回了同一 ID 的新版记录。
  Future<void> migrateFollowTagOrder() async {
    final legacyKeys = tagBox.keys.whereType<int>().toList()..sort();
    if (legacyKeys.isEmpty) return;

    final ordered = <String, FollowUserTag>{};
    for (final key in legacyKeys) {
      final tag = tagBox.get(key)!;
      ordered[tag.id] = tagBox.get(tag.id) ?? tag;
    }
    for (final tag in tagBox.values) {
      ordered.putIfAbsent(tag.id, () => tag);
    }
    // 先写入所有 ID 键，再移除旧键。中途退出时下次启动可安全重试。
    await updateFollowTagOrder(ordered.values.toList());
    await tagBox.deleteAll(legacyKeys);
  }

  // follow_user_tag 相关逻辑
  bool getFollowTagExist(String id) {
    return tagBox.containsKey(id);
  }

  // 删除标签
  Future deleteFollowTag(String id) async {
    await tagBox.delete(id);
  }

  FollowUserTag? getFollowTag(String tag) {
    return tagBox.values.firstWhereOrNull((item) => item.tag == tag);
  }

  // 判断标签名称是否重复
  bool getFollowTagExistByTag(String tag) {
    return tagBox.values.any((item) => item.tag == tag);
  }

  // 获取标签列表
  List<FollowUserTag> getFollowTagList() {
    return tagBox.values.sorted((a, b) {
      final order = (a.sortIndex ?? -1).compareTo(b.sortIndex ?? -1);
      return order != 0 ? order : a.id.compareTo(b.id);
    });
  }

  /// 兼容单标签旧库。索引只由关注记录重建，保留空标签和用户顺序。
  Future<void> rebuildFollowTagMemberships() async {
    final members = <String, List<String>>{};
    for (final user in followBox.values) {
      for (final name in user.tagNames) {
        (members[name] ??= []).add(user.id);
      }
    }
    final changes = <String, FollowUserTag>{};
    var order =
        (tagBox.values.map((t) => t.sortIndex ?? -1).maxOrNull ?? -1) + 1;
    for (final tag in tagBox.values) {
      final ids = members.remove(tag.tag) ?? <String>[];
      if (!const ListEquality<String>().equals(ids, tag.userId)) {
        changes[tag.id] = tag.copyWith(userId: ids);
      }
    }
    for (final entry in members.entries) {
      final id = uuid.v4();
      changes[id] = FollowUserTag(
          id: id, tag: entry.key, userId: entry.value, sortIndex: order++);
    }
    if (changes.isNotEmpty) await tagBox.putAll(changes);
  }

  // 修改标签
  Future updateFollowTag(FollowUserTag followTag) async {
    await tagBox.put(followTag.id, followTag);
  }

  // 添加标签
  Future<FollowUserTag> addFollowTag(String tag) async {
    final existing = getFollowTag(tag);
    if (existing != null) return existing;
    final uniqueId = uuid.v4();
    final followUserTag = FollowUserTag(
      id: uniqueId,
      tag: tag,
      userId: [],
      sortIndex:
          (tagBox.values.map((t) => t.sortIndex ?? -1).maxOrNull ?? -1) + 1,
    );
    await tagBox.put(uniqueId, followUserTag);
    return followUserTag;
  }

  Future<void> updateFollowTagOrder(List<FollowUserTag> tags) {
    return tagBox.putAll({
      for (var i = 0; i < tags.length; i++)
        tags[i].id: tags[i].copyWith(sortIndex: i),
    });
  }

  bool getFollowExist(String id) {
    return followBox.containsKey(id);
  }

  List<FollowUser> getFollowList() {
    return followBox.values.toList();
  }

  Future addFollow(FollowUser follow) async {
    await followBox.put(follow.id, follow);
  }

  Future addFollows(Iterable<FollowUser> follows) async {
    await followBox.putAll({
      for (final follow in follows) follow.id: follow,
    });
  }

  Future deleteFollow(String id) async {
    await followBox.delete(id);
  }

  History? getHistory(String id) {
    if (historyBox.containsKey(id)) {
      return historyBox.get(id);
    }
    return null;
  }

  Future<void> addOrUpdateHistory(
    History history, {
    String? previousRoomId,
    bool xiaohongshuRoomVerified = true,
  }) {
    if (history.siteId != Constant.kXiaohongshu) {
      return _addOrUpdateHistoryNow(history);
    }
    final result = _xiaohongshuHistoryQueue.then((_) => _addOrUpdateHistoryNow(
          history,
          previousRoomId: previousRoomId,
          xiaohongshuRoomVerified: xiaohongshuRoomVerified,
        ));
    _xiaohongshuHistoryQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<void> _addOrUpdateHistoryNow(
    History history, {
    String? previousRoomId,
    bool xiaohongshuRoomVerified = true,
  }) async {
    final existingRoom = historyBox.get(history.id);
    final hostId = normalizeXiaohongshuHostId(history.xiaohongshuHostId) ??
        normalizeXiaohongshuHostId(existingRoom?.xiaohongshuHostId);
    if (history.siteId == Constant.kXiaohongshu &&
        hostId != null &&
        hostId.isNotEmpty) {
      final previousHost = normalizeXiaohongshuHostId(existingRoom?.xiaohongshuHostId);
      if (previousHost != null && previousHost != hostId) return;
      history.xiaohongshuHostId = hostId;
      final sameHost = historyBox.values
          .where((item) =>
              item.siteId == Constant.kXiaohongshu &&
              (normalizeXiaohongshuHostId(item.xiaohongshuHostId) == hostId ||
                  (xiaohongshuRoomVerified && item.roomId == previousRoomId &&
                      normalizeXiaohongshuHostId(item.xiaohongshuHostId) == null)))
          .toList(growable: false);
      if (!xiaohongshuRoomVerified && sameHost.isNotEmpty) {
        final current = sameHost
            .reduce((a, b) => a.updateTime.isAfter(b.updateTime) ? a : b);
        final updatedCurrent = History(
          id: current.id,
          roomId: current.roomId,
          siteId: current.siteId,
          userName: current.userName,
          face: current.face,
          updateTime: history.updateTime.isAfter(current.updateTime)
              ? history.updateTime
              : current.updateTime,
          xiaohongshuHostId: hostId,
        );
        await historyBox.put(updatedCurrent.id, updatedCurrent);
        final obsoleteIds = sameHost
            .map((item) => item.id)
            .where((id) => id != current.id)
            .toSet();
        if (obsoleteIds.isNotEmpty) {
          await historyBox.deleteAll(obsoleteIds);
        }
        return;
      }
      var latestVisit = history.updateTime;
      for (final item in sameHost) {
        if (item.updateTime.isAfter(latestVisit)) {
          latestVisit = item.updateTime;
        }
      }
      final verifiedCurrent = History(
        id: history.id,
        roomId: history.roomId,
        siteId: history.siteId,
        userName: history.userName,
        face: history.face,
        updateTime: latestVisit,
        xiaohongshuHostId: hostId,
      );
      await historyBox.put(verifiedCurrent.id, verifiedCurrent);
      final obsoleteIds = sameHost
          .map((item) => item.id)
          .where((id) => id != verifiedCurrent.id)
          .toSet();
      if (obsoleteIds.isNotEmpty) {
        await historyBox.deleteAll(obsoleteIds);
      }
      return;
    }
    await historyBox.put(history.id, history);
  }

  String? getXiaohongshuHostIdForRoom(String roomId) {
    final follow = followBox.get('${Constant.kXiaohongshu}_$roomId');
    final followHostId = normalizeXiaohongshuHostId(follow?.xiaohongshuHostId);
    if (followHostId != null) return followHostId;
    final history = historyBox.get('${Constant.kXiaohongshu}_$roomId');
    return normalizeXiaohongshuHostId(history?.xiaohongshuHostId);
  }

  FollowUser? findXiaohongshuFollow({
    required String roomId,
    String? hostId,
  }) {
    final normalizedHostId = normalizeXiaohongshuHostId(hostId);
    FollowUser? roomMatch;
    FollowUser? hostMatch;
    FollowUser? exactMatch;
    for (final follow in followBox.values) {
      if (follow.siteId != Constant.kXiaohongshu) continue;
      final storedHostId = normalizeXiaohongshuHostId(follow.xiaohongshuHostId);
      if (normalizedHostId != null && storedHostId == normalizedHostId) {
        hostMatch ??= follow;
        if (follow.roomId == roomId) exactMatch = follow;
      }
      if (follow.roomId == roomId &&
          (normalizedHostId == null ||
              storedHostId == null ||
              storedHostId == normalizedHostId)) {
        roomMatch ??= follow;
      }
    }
    return exactMatch ?? hostMatch ?? roomMatch;
  }

  List<History> getHistores() {
    var his = historyBox.values.toList();
    his.sort((a, b) => b.updateTime.compareTo(a.updateTime));
    return his;
  }
}
