import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/mine/account/account_controller.dart';
import 'package:simple_live_app/modules/mine/account/account_page.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/huya_account_service.dart';

class _BiliAccount extends BiliBiliAccountService {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _HuyaAccount extends HuyaAccountService {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _AccountController extends AccountController {
  final _summary = '未登录'.obs;

  // Skip the Douyin cookie countdown timer in this page test.
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  String getDouyuCookieSummaryText() => _summary.value;
  @override
  String getDouyinCookieSummaryText() => _summary.value;
  @override
  String getXiaohongshuCookieSummaryText() => _summary.value;
  @override
  String getKuaishouCookieSummaryText() => _summary.value;
}

void main() {
  testWidgets('账号管理只显示一个虎牙入口，点击可打开登录菜单', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    Get.put<BiliBiliAccountService>(_BiliAccount());
    Get.put<HuyaAccountService>(_HuyaAccount());
    Get.put<AccountController>(_AccountController());

    await tester.pumpWidget(const GetMaterialApp(home: AccountPage()));
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile));
    expect(
      tiles.map((tile) => (tile.title as Text).data),
      ['哔哩哔哩', '斗鱼直播', '虎牙直播', '抖音直播', '小红书直播', '快手直播'],
    );
    await tester.tap(find.text('虎牙直播'));
    await tester.pumpAndSettle();
    expect(find.text('虎牙账号'), findsOneWidget);
    expect(find.text('扫码登录'), findsOneWidget);
  });
}
