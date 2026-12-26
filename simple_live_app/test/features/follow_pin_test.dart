import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_page.dart';
import 'package:simple_live_app/routes/app_pages.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Controller extends FollowUserController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _OfflineFollows extends FollowService {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _MemoryDB extends DBService {
  @override
  Future<void> addFollow(FollowUser follow) async {}

  @override
  Future<void> addFollows(Iterable<FollowUser> follows) async {}
}

FollowUser _user(String id, int day, {bool special = false, int status = 2}) =>
    FollowUser.fromJson({
      'id': id,
      'roomId': id,
      'siteId': 'test',
      'userName': id,
      'addTime': DateTime(2026, 1, day).toIso8601String(),
      'isSpecialFollow': special,
    })
      ..liveStatus.value = status;

Future<void> _dragPin(WidgetTester tester, String from, String to) async {
  final start = tester.getCenter(find.text(from));
  final end = tester.getCenter(find.text(to));
  final drag = await tester.startGesture(start);
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  for (var step = 1; step <= 10; step++) {
    await drag.moveTo(Offset.lerp(start, end, step / 10)!);
    await tester.pump(const Duration(milliseconds: 32));
  }
  await drag.up();
  await tester.pumpAndSettle();
}

void main() {
  late FollowService follows;
  setUp(() {
    follows = Get.put<FollowService>(_OfflineFollows());
  });
  tearDown(Get.reset);

  test(
      'only live pins take priority and the saved order survives status changes',
      () async {
    Get.put<DBService>(_MemoryDB());
    final special = _user('special', 1, special: true, status: 0);
    final manual = _user('manual', 2);
    final older = _user('older', 3);
    final newer = _user('newer', 4);
    final offline = _user('offline', 5, status: 1);
    follows.followList.assignAll([special, manual, older, newer, offline]);
    await follows.setPinnedFollow(manual, true);
    expect(follows.pinnedFollowList, [special, manual]);
    expect(follows.followList, [manual, newer, older, offline, special]);
    special.liveStatus.value = 2;
    follows.filterData();
    expect(follows.liveList, [special, manual, newer, older]);
    await follows.movePinnedFollow(manual, -1);
    expect(follows.liveList, [manual, special, newer, older]);
    manual.liveStatus.value = 1;
    follows.filterData();
    expect(follows.followList, [special, newer, older, offline, manual]);
    expect(follows.pinnedFollowList, [manual, special]);
  });

  test('Hive and JSON preserve order and independent special follow opt-out',
      () async {
    final directory = await Directory.systemTemp.createTemp('follow_pin_');
    Hive.init(directory.path);
    Hive.registerAdapter(FollowUserAdapter());
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    final db = Get.put(
        DBService()..followBox = await Hive.openBox<FollowUser>('pins'));
    final special = _user('special', 1, special: true);
    final first = _user('first', 2);
    final second = _user('second', 3);
    follows.followList.assignAll([special, first, second]);
    await follows.setPinnedFollow(first, true);
    await follows.setPinnedFollow(second, true);
    await follows.movePinnedFollow(second, -1);
    await follows.setPinnedFollow(special, false);
    await db.followBox.close();
    db.followBox = await Hive.openBox<FollowUser>('pins');
    void check(List<FollowUser> items) {
      follows.followList.assignAll(items);
      expect(
          follows.pinnedFollowList.map((item) => item.id), ['second', 'first']);
      expect(items.singleWhere((item) => item.id == 'special').isSpecialFollow,
          isTrue);
      expect(follows.pinnedFollowList.any((item) => item.isSpecialFollow),
          isFalse);
    }

    check(db.followBox.values.toList());
    final data = jsonDecode(follows.generateJson()) as List;
    check(data.map((entry) => FollowUser.fromJson(entry)).toList());
  });

  testWidgets('manage special and ordinary follows together on a small screen',
      (tester) async {
    Get.put<DBService>(_MemoryDB());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.reset);
    final special = _user('特别主播', 1, special: true, status: 1);
    final middle = _user('中间主播', 2, special: true)..specialFollowOrder = 1;
    final manual = _user('普通主播', 3);
    follows.followList.assignAll([special, middle, manual]);
    Get.put<AppSettingsController>(_Settings());
    Get.put<FollowUserController>(_Controller());
    await tester.pumpWidget(GetMaterialApp(
      home: const FollowUserPage(),
      getPages: AppPages.routes,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('置顶管理'));
    await tester.pumpAndSettle();
    expect(find.text('特别主播'), findsOneWidget);
    await tester.tap(find.byTooltip('添加主播'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('普通主播'));
    await tester.pumpAndSettle();
    expect(manual.isSpecialFollow, isFalse);
    expect(follows.pinnedFollowList, [special, middle, manual]);
    await _dragPin(tester, '普通主播', '特别主播');
    expect(follows.pinnedFollowList, [manual, special, middle]);
    expect(follows.liveList, [manual, middle]);
    await _dragPin(tester, '普通主播', '中间主播');
    expect(follows.pinnedFollowList, [special, middle, manual]);
    expect(follows.liveList, [middle, manual]);
    await tester.tap(find.byTooltip('移除').first);
    await tester.pumpAndSettle();
    expect(special.isSpecialFollow, isTrue);
    expect(follows.pinnedFollowList, [middle, manual]);
    expect(find.text('特别主播'), findsNothing);
  });
}
