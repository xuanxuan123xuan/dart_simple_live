import 'package:simple_live_tv_app/app/app_focus_node.dart';
import 'package:simple_live_core/simple_live_core.dart' show LiveTextOrder;
import 'package:simple_live_tv_app/app/controller/base_controller.dart';
import 'package:simple_live_tv_app/app/utils.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/models/db/history.dart';
import 'package:simple_live_tv_app/services/db_service.dart';

enum HistorySort { time, name, platform }

class HistoryController extends BasePageController<History> {
  final _focusNodes = <String, AppFocusNode>{};
  AppFocusNode node(String key) =>
      _focusNodes.putIfAbsent(key, AppFocusNode.new);

  @override
  void onClose() {
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.onClose();
  }

  final search = ''.obs;
  final sort = HistorySort.time.obs;
  final selecting = false.obs;
  final selected = <String>{}.obs;
  void applyFilters() {
    final keyword = search.value.trim().toLowerCase();
    final items = DBService.instance
        .getHistores()
        .where((item) => [
              item.userName,
              item.roomId,
              item.siteId,
              Sites.allSites[item.siteId]?.name ?? ''
            ].any((s) => s.toLowerCase().contains(keyword)))
        .toList();
    final textOrder = LiveTextOrder();
    items.sort((a, b) => switch (sort.value) {
          HistorySort.time => b.updateTime.compareTo(a.updateTime),
          HistorySort.name => textOrder.compare(a.userName, b.userName),
          HistorySort.platform => textOrder.compare(
              Sites.allSites[a.siteId]?.name ?? a.siteId,
              Sites.allSites[b.siteId]?.name ?? b.siteId),
        });
    final visible = items.map((e) => e.id).toSet();
    selected.removeWhere((id) => !visible.contains(id));
    list.assignAll(items);
    pageEmpty.value = items.isEmpty;
  }

  void toggle(String id) {
    if (!selected.remove(id)) selected.add(id);
  }

  void selectAll() => selected.addAll(list.map((item) => item.id));
  void invert() {
    for (final item in list) {
      toggle(item.id);
    }
  }

  Future<void> deleteSelected() async {
    if (selected.isEmpty ||
        !await Utils.showAlertDialog('确定删除选中的 ${selected.length} 条记录吗?',
            title: '删除记录')) {
      return;
    }
    await DBService.instance.historyBox.deleteAll(selected.toList());
    selected.clear();
    selecting.value = false;
    applyFilters();
  }

  @override
  void onInit() {
    refreshData();
    super.onInit();
  }

  @override
  Future<List<History>> getData(int page, int pageSize) {
    if (page > 1) {
      return Future.value([]);
    }
    applyFilters();
    return Future.value(list.toList());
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
    var result = await Utils.showAlertDialog("确定要删除此记录吗?", title: "删除记录");
    if (!result) {
      return;
    }
    await DBService.instance.historyBox.delete(item.id);
    applyFilters();
  }
}
