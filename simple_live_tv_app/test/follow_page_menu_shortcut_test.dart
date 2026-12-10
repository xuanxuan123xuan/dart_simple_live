import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/modules/follow_user/follow_user_page.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';

import 'support/multi_room_ui_fixture.dart';

class _FollowService extends FollowUserService {
  int refreshes = 0;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> onFollowPageEntered() async {}

  @override
  void onFollowPageExited() {}

  @override
  Future<void> refreshAllStatus() async {
    refreshes++;
  }
}

void main() {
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
