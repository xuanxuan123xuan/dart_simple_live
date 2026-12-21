/// 每个关注独立记录标签。删除只作用于本机见过的添加操作，
/// 因此离线新增不会被另一台设备的旧快照覆盖。
class FollowTagState {
  final _adds = <String, Set<String>>{};
  final _removed = <String, Set<String>>{};

  FollowTagState();

  static Iterable<String> _names(Iterable values) => values
      .whereType<String>()
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty && s != '全部');

  factory FollowTagState.fromRow(Map row) {
    final value = FollowTagState();
    final state = row['tagState'];
    if (state is Map && state['adds'] is Map && state['removed'] is Map) {
      value._read(value._adds, state['adds']);
      value._read(value._removed, state['removed']);
    } else {
      final names = row['tagNames'] ?? row['tags'];
      for (final name in _names(names is List ? names : [row['tag']])) {
        value._adds[name] = {'legacy'};
      }
    }
    return value;
  }

  void _read(Map<String, Set<String>> target, Map source) {
    for (final entry in source.entries) {
      final tokens = entry.value;
      if (tokens is! Iterable) continue;
      for (final name in _names([entry.key])) {
        (target[name] ??= {}).addAll(
          tokens.whereType<String>().where((s) => s.isNotEmpty),
        );
      }
    }
  }

  List<String> get names => _adds.keys
      .where(
        (name) => _adds[name]!.any(
          (id) => !(_removed[name]?.contains(id) ?? false),
        ),
      )
      .toList()
    ..sort();

  void merge(FollowTagState other) {
    _read(_adds, other._adds);
    _read(_removed, other._removed);
  }

  void edit({
    required String Function() token,
    Iterable<String> add = const [],
    Iterable<String> remove = const [],
  }) {
    for (final name in _names(remove)) {
      (_removed[name] ??= {}).addAll({'legacy', ...?_adds[name]});
    }
    final active = names.toSet();
    for (final name in _names(add)) {
      if (active.add(name)) (_adds[name] ??= {}).add(token());
    }
  }

  Map<String, dynamic> toJson() => {
        'adds': {
          for (final e in _adds.entries) e.key: e.value.toList()..sort()
        },
        'removed': {
          for (final e in _removed.entries) e.key: e.value.toList()..sort(),
        },
      };
}
