import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/modules/follow_user/follow_user_page.dart';
import 'package:simple_live_tv_app/routes/app_pages.dart';
import 'package:simple_live_tv_app/services/current_room_service.dart';
import 'package:simple_live_tv_app/services/db_service.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';

import 'support/multi_room_ui_fixture.dart';

class _FollowService extends FollowUserService {
  int refreshes = 0;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> refreshVisiblePreviews(
    Iterable<FollowUser> items, {
    bool force = false,
  }) async {}

  @override
  Future<void> onFollowPageEntered() async {}

  @override
  void onFollowPageExited() {}

  @override
  Future<void> refreshAllStatus() async {
    refreshes++;
  }
}

class _MemoryDB extends DBService {
  @override
  Future<void> addFollow(FollowUser follow) async {}

  @override
  Future<void> addFollows(Iterable<FollowUser> follows) async {}
}

void main() {
  testWidgets('pin manager adds, moves and removes with the TV remote',
      (tester) async {
    final follows = _FollowService();
    Get.put<AppSettingsController>(MultiRoomUiSettings());
    Get.put<DBService>(_MemoryDB());
    Get.put(CurrentRoomService());
    Get.put<FollowUserService>(follows);
    addTearDown(Get.reset);
    const size = Size(1920, 1080);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final special = FollowUser.fromJson({
      'siteId': 'douyu',
      'roomId': '1',
      'userName': '特别主播',
      'isSpecialFollow': true,
    });
    final manual = FollowUser.fromJson(
        {'siteId': 'douyu', 'roomId': '2', 'userName': '普通主播'});
    follows.allList.assignAll([special, manual]);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: size,
      builder: (_, __) => GetMaterialApp(
        home: const FollowUserPage(),
        getPages: AppPages.routes,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('置顶序列'));
    await tester.pumpAndSettle();
    expect(find.text('特别主播'), findsOneWidget);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    expect(find.text('加入'), findsOneWidget);
    await press(LogicalKeyboardKey.select);
    expect(follows.pinnedFollowList, [special, manual]);
    expect(manual.isSpecialFollow, isFalse);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.select);
    expect(follows.pinnedFollowList, [manual, special]);
    // Focus should follow the moved anchor, so another down move is a no-op.
    await press(LogicalKeyboardKey.select);
    expect(follows.pinnedFollowList, [manual, special]);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    expect(special.isSpecialFollow, isTrue);
    expect(follows.pinnedFollowList, [manual]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Android follow page handles a short menu press only while focused',
      (tester) async {
    final follows = _FollowService();
    Get.put<AppSettingsController>(MultiRoomUiSettings());
    Get.put<FollowUserService>(follows);
    addTearDown(Get.reset);
    const size = Size(1920, 1080);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: size,
      builder: (_, __) => const GetMaterialApp(home: FollowUserPage()),
    ));
    await tester.pumpAndSettle();

    const menu = LogicalKeyboardKey.contextMenu;
    await tester.sendKeyDownEvent(menu);
    await tester.sendKeyRepeatEvent(menu);
    expect(follows.refreshes, 0);
    await tester.sendKeyUpEvent(menu);
    expect(follows.refreshes, 1);

    await tester.sendKeyDownEvent(menu);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyUpEvent(menu);
    expect(follows.refreshes, 1);

    await tester.sendKeyDownEvent(menu);
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(menu);
    await tester.sendKeyEvent(menu);
    expect(follows.refreshes, 1);
    Get.back();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(menu);
    expect(follows.refreshes, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
