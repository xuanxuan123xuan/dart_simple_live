import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/live_item_deduplication.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_core/simple_live_core.dart';

class HomeListController extends BasePageController<LiveRoomItem> {
  final Site site;
  bool _hasMore = false;
  final _seenRoomIds = <String>{};

  HomeListController(this.site);

  @override
  Future<List<LiveRoomItem>> getData(int page, int pageSize) async {
    var result = await site.liveSite.getRecommendRooms(page: page);
    _hasMore = result.hasMore;
    if (page == 1) _seenRoomIds.clear();
    return uniqueLiveItems(result.items, _seenRoomIds);
  }

  @override
  bool hasMoreForPage({
    required List<LiveRoomItem> items,
    required int page,
    required int pageSize,
  }) {
    return _hasMore;
  }
}
