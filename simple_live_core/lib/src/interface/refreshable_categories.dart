import '../model/live_category.dart';
import 'live_site.dart';

abstract interface class CategorySnapshotStore {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> snapshot);
}

/// Normal navigation reads the cache. Only explicit refresh bypasses it.
abstract interface class RefreshableCategories implements LiveSite {
  Stream<List<LiveCategory>> get categoryUpdates;
  Future<List<LiveCategory>> refreshCategories();
}
