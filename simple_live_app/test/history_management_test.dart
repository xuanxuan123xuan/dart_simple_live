import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/services/db_service.dart';

class _HistoryDB extends DBService {
  @override
  List<History> getHistores() => [
        for (final (site, id, name) in [
          ('huya', '101', '张三'),
          ('douyu', '202', '阿明'),
          ('huya', '333', 'Bob')
        ])
          History(
              id: '${site}_$id',
              siteId: site,
              roomId: id,
              userName: name,
              face: '',
              updateTime: DateTime(2026, 1, int.parse(id[0]))),
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('仅对当前筛选结果反选和删除，切换筛选后移除隐藏项', () {
    Get.put<DBService>(_HistoryDB());
    addTearDown(Get.reset);
    final controller = HistoryController();
    controller.sort.value = HistorySort.name;
    controller.applyFilters();
    expect(controller.list.map((item) => item.userName), ['阿明', 'Bob', '张三']);
    controller.selectVisible();
    controller.search.value = 'HUYA';
    controller.applyFilters();
    expect(controller.selected, unorderedEquals(['huya_101', 'huya_333']));
    controller.invertVisible();
    expect(controller.selected, isEmpty);
    controller.search.value = '333';
    controller.applyFilters();
    controller.selectVisible();
    expect(controller.selected, ['huya_333']);
    controller.search.value = '阿明';
    controller.applyFilters();
    expect(controller.list.single.roomId, '202');
    expect(controller.selected, isEmpty);
  });
}
