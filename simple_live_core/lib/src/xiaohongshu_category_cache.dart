import 'dart:async';

import 'common/core_log.dart';
import 'interface/refreshable_categories.dart';
import 'model/live_category.dart';
import 'xiaohongshu_category_images.dart';

class XiaohongshuCategoryCache {
  XiaohongshuCategoryCache(this._fetch, this._store, this._now);

  static const _ttl = Duration(hours: 12);
  final Future<List<LiveCategory>> Function() _fetch;
  final CategorySnapshotStore? _store;
  final DateTime Function() _now;
  final _images = XiaohongshuCategoryImages();
  final _updates = StreamController<List<LiveCategory>>.broadcast();
  Stream<List<LiveCategory>> get updates => _updates.stream;

  Future<void>? _restoration;
  Future<List<LiveCategory>>? _pending;
  LiveCategory? _root;
  DateTime? _savedAt;

  int get remainingSeconds {
    final saved = _savedAt;
    if (saved == null) return 0;
    return saved
        .add(_ttl)
        .difference(_now())
        .inSeconds
        .clamp(0, _ttl.inSeconds);
  }

  Future<List<LiveCategory>> read({bool waitForRefresh = false}) async {
    await (_restoration ??= _restore());
    if (_root == null) return refresh();
    if (remainingSeconds == 0) {
      final update = refresh().catchError((Object error) {
        CoreLog.i('[xhs-category] refresh failed: ${error.runtimeType}');
        return _render();
      });
      // The LAN client cannot subscribe to our update stream.
      if (waitForRefresh) return update;
      unawaited(update);
    }
    return _render();
  }

  int _revision = 0;

  void invalidatePending() {
    _revision++;
    _pending = null;
  }

  Future<List<LiveCategory>> refresh() {
    final revision = _revision;
    return _pending ??= _refresh(revision).whenComplete(() {
      if (revision == _revision) _pending = null;
    });
  }

  Future<List<LiveCategory>> _refresh(int revision) async {
    await (_restoration ??= _restore());
    if (revision != _revision) return _render();
    final result = await _fetch();
    if (revision != _revision) return _render();
    if (result.isEmpty || result.single.children.isEmpty) return _render();
    _root = result.single;
    _savedAt = _now().toUtc();
    try {
      await _store?.write({
        'version': 1,
        'savedAt': _savedAt!.toIso8601String(),
        'categories': [_root!.toJson()],
      });
    } catch (error) {
      CoreLog.i('[xhs-category] snapshot write failed: ${error.runtimeType}');
    }
    final categories = _render();
    if (revision == _revision) _updates.add(categories);
    return categories;
  }

  Future<void> _restore() async {
    try {
      final raw = await _store?.read();
      if (raw == null || raw['version'] != 1) return;
      final saved = DateTime.parse(raw['savedAt'] as String);
      if (saved.isAfter(_now())) return;
      final root = LiveCategory.fromJson(
        Map<String, dynamic>.from((raw['categories'] as List).single as Map),
      );
      if (root.id != 'xiaohongshu' ||
          root.name.trim().isEmpty ||
          root.children.isEmpty ||
          root.children.any((item) =>
              item.parentId != root.id ||
              item.id.trim().isEmpty ||
              item.name.trim().isEmpty)) {
        return;
      }
      _root = root;
      _savedAt = saved;
    } catch (error) {
      CoreLog.i('[xhs-category] invalid snapshot: ${error.runtimeType}');
    }
  }

  void rememberImages(String source, List<LiveCategory> categories) {
    final children = _root?.children;
    final before = children?.map(_images.resolve).toList();
    _images.remember(source, categories);
    if (children == null) return;
    for (var i = 0; i < children.length; i++) {
      if (before![i] != _images.resolve(children[i])) {
        _updates.add(_render());
        break;
      }
    }
  }

  // Keep the snapshot provider-only so newly loaded pictures can replace
  // static fallbacks without refreshing the Xiaohongshu catalog.
  List<LiveCategory> _render() {
    final root = _root;
    if (root == null) return [];
    return [
      LiveCategory(
        id: root.id,
        name: root.name,
        children: [
          for (final item in root.children)
            LiveSubCategory(
              id: item.id,
              name: item.name,
              parentId: item.parentId,
              pic: _images.resolve(item),
            ),
        ],
      ),
    ];
  }
}
