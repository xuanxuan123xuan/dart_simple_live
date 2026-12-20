/// 两端使用相同的置顶规则，管理页保留未开播成员的位置。
mixin FollowPin {
  String get id;
  DateTime get addTime;
  bool get isLiveForPin;
  bool get isSpecialFollow;
  set isSpecialFollow(bool value);
  int get specialFollowOrder;
  set specialFollowOrder(int value);

  /// null 跟随特别关注，true 独立置顶，false 单独移出特别关注的置顶。
  bool? get pinOverride;
  set pinOverride(bool? value);

  bool get inPinnedSequence => pinOverride ?? isSpecialFollow;

  static bool? parseOverride(Object? value) => switch (value) {
    true || 1 => true,
    false || 0 => false,
    _ => null,
  };

  void setSpecialFollow(bool enabled, Iterable<FollowPin> follows) {
    if (enabled == isSpecialFollow) return;
    if (pinOverride != true) {
      pinOverride = null;
      specialFollowOrder = enabled ? _nextOrder(follows) : 0;
    }
    isSpecialFollow = enabled;
  }

  void setPinned(bool enabled, Iterable<FollowPin> follows) {
    if (enabled == inPinnedSequence) return;
    specialFollowOrder = enabled ? _nextOrder(follows) : 0;
    pinOverride = enabled ? true : (isSpecialFollow ? false : null);
  }

  static int _nextOrder(Iterable<FollowPin> follows) {
    var next = 0;
    for (final item in follows) {
      if (item.inPinnedSequence && item.specialFollowOrder >= next) {
        next = item.specialFollowOrder + 1;
      }
    }
    return next;
  }

  static int _comparePins(FollowPin a, FollowPin b) {
    final order = a.specialFollowOrder.compareTo(b.specialFollowOrder);
    if (order != 0) return order;
    final time = b.addTime.compareTo(a.addTime);
    return time != 0 ? time : a.id.compareTo(b.id);
  }

  static int compareFollows(FollowPin a, FollowPin b) {
    final aLive = a.isLiveForPin;
    final bLive = b.isLiveForPin;
    if (aLive != bLive) return aLive ? -1 : 1;
    if (aLive) {
      if (a.inPinnedSequence != b.inPinnedSequence) {
        return a.inPinnedSequence ? -1 : 1;
      }
      if (a.inPinnedSequence) return _comparePins(a, b);
    }
    return b.addTime.compareTo(a.addTime);
  }

  static List<T> sequence<T extends FollowPin>(Iterable<T> follows) =>
      follows.where((item) => item.inPinnedSequence).toList()
        ..sort(_comparePins);

  /// 旧记录的顺序可能相同，第一次移动时统一编号。
  static List<T> move<T extends FollowPin>(
    Iterable<T> follows,
    T item,
    int offset,
  ) {
    final pins = sequence(follows);
    final index = pins.indexWhere((pin) => pin.id == item.id);
    if (index < 0) return [];
    final target = (index + offset).clamp(0, pins.length - 1);
    if (index == target) return [];
    pins.insert(target, pins.removeAt(index));
    final changed = <T>[];
    for (var i = 0; i < pins.length; i++) {
      if (pins[i].specialFollowOrder == i) continue;
      pins[i].specialFollowOrder = i;
      changed.add(pins[i]);
    }
    return changed;
  }
}
