import 'package:simple_live_core/simple_live_core.dart' show LiveTextOrder;
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/services/db_service.dart';

enum HistorySort { time, name, platform }

class HistoryController extends BasePageController<History> {
  final RoomSelectionCallback? onRoomSelected;
  final search = ''.obs;
  final sort = HistorySort.time.obs;
  final selecting = false.obs;
  final selected = <String>{}.obs;

  void applyFilters() {
    final keyword = search.value.trim().toLowerCase();
    final items = DBService.instance.getHistores().where((item) {
      final platform = Sites.allSites[item.siteId]?.name ?? item.siteId;
      return [item.userName, item.roomId, item.siteId, platform]
          .any((value) => value.toLowerCase().contains(keyword));
    }).toList();
    final textOrder = LiveTextOrder();
    items.sort((a, b) {
      switch (sort.value) {
        case HistorySort.time:
          return b.updateTime.compareTo(a.updateTime);
        case HistorySort.name:
          return textOrder.compare(a.userName, b.userName);
        case HistorySort.platform:
          return textOrder.compare(Sites.allSites[a.siteId]?.name ?? a.siteId,
              Sites.allSites[b.siteId]?.name ?? b.siteId);
      }
    });
    final visible = items.map((e) => e.id).toSet();
    selected.removeWhere((id) => !visible.contains(id));
    list.assignAll(items);
    pageEmpty.value = items.isEmpty;
  }

  void toggleSelection(String id) {
    if (!selected.remove(id)) selected.add(id);
  }

  void selectVisible() => selected.addAll(list.map((item) => item.id));
  void invertVisible() {
    for (final item in list) {
      toggleSelection(item.id);
    }
  }

  Future<void> deleteSelected() async {
    if (selected.isEmpty) return;
    if (!await Utils.showAlertDialog('确定删除选中的 ${selected.length} 条记录吗?',
        title: '删除记录')) {
      return;
    }
    await DBService.instance.historyBox.deleteAll(selected.toList());
    selected.clear();
    selecting.value = false;
    applyFilters();
  }

  HistoryController({
    this.onRoomSelected,
  });

  @override
  Future<List<History>> getData(int page, int pageSize) {
    if (page > 1) {
      return Future.value([]);
    }
    applyFilters();
    return Future.value(list.toList());
  }

  @override
  bool hasMoreForPage({
    required List<History> items,
    required int page,
    required int pageSize,
  }) {
    return false;
  }

  void clean() async {
    var result = await Utils.showAlertDialog("确定要清空观看记录吗?", title: "清空观看记录");
    if (!result) {
      return;
    }
    await DBService.instance.historyBox.clear();
    applyFilters();
  }

  void removeItem(History item) async {
    await DBService.instance.historyBox.delete(item.id);
    applyFilters();
  }
}
