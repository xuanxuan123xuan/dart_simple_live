import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/modules/follow_user/follow_management_page.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';
import 'package:simple_live_tv_app/widgets/button/highlight_button.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Service extends FollowUserService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> editFollowTags(Iterable<FollowUser> items,
      {Iterable<String> add = const [],
      Iterable<String> remove = const []}) async {
    for (final item in items) {
      final tags = item.tags;
      tags.edit(token: () => 'new', add: add, remove: remove);
      item.tags = tags;
    }
    sortList();
  }
}

FollowUser makeUser(String name, {String? tag, bool pinned = false}) {
  final item = FollowUser(
      id: name,
      roomId: name,
      siteId: 'test',
      userName: name,
      face: '',
      addTime: DateTime(2026),
      pinOverride: pinned);
  if (tag != null) item.includeLegacyTag(tag);
  return item;
}

void main() {
  late _Service service;
  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
    service = Get.put<FollowUserService>(_Service()) as _Service;
  });
  tearDown(Get.reset);

  test('tag filtering covers all pages and alternate sorting retains pins', () {
    final pinned = makeUser('z', tag: '音乐', pinned: true);
    final users = List.generate(
        450,
        (i) => makeUser('user${i.toString().padLeft(3, '0')}',
            tag: i.isEven ? '音乐' : null));
    service.allList.assignAll([pinned, ...users]);
    service.setTagFilter('音乐');
    expect(service.filteredFollowUsers.length, 226);
    service.setFollowSort(TvFollowSort.name);
    expect(service.filteredFollowUsers.first, pinned);
    expect(service.filteredFollowUsers[1].userName, 'user000');
    service.setTagFilter('');
    expect(service.filteredFollowUsers.length, 451);
  });

  testWidgets('remote selection and batch tags preserve partial membership',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final a = makeUser('主播A', tag: '音乐');
    final b = makeUser('主播B');
    service.allList.assignAll([a, b]);
    await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(1920, 1080),
        builder: (_, __) =>
            const GetMaterialApp(home: FollowManagementPage())));
    await tester.pumpAndSettle();
    expect(find.text('关注管理'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, isNotNull);
    final selectAll = tester.widget<HighlightButton>(find.ancestor(
        of: find.text('全选结果'), matching: find.byType(HighlightButton)));
    selectAll.focusNode.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('已选 2'), findsOneWidget);
    service.setTagFilter('音乐');
    await tester.pumpAndSettle();
    expect(find.text('已选 2'), findsOneWidget);
    service.setTagFilter('');
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑标签'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isNull);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(a.tagNames, ['音乐']);
    expect(b.tagNames, isEmpty);
    await tester.tap(find.text('编辑标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音乐'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(b.tagNames, ['音乐']);
  });
}
