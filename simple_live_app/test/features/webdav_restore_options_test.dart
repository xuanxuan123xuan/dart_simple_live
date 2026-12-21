import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_page.dart';

class _WebDAVController extends RemoteSyncWebDAVController {
  @override
  void doWebDAVInit() {}
}

void main() {
  test('仅恢复关注时，新旧备份均排除设置、账号、历史和屏蔽项', () {
    const selection = {WebDAVRestoreItem.follows};
    final options = RemoteSyncWebDAVController.restoreProfileOptions(selection);
    expect(options.follows, isTrue);
    expect(options.overwriteFollows, isFalse);
    expect(
        RemoteSyncWebDAVController.restoreProfileOptions(selection,
                overwriteFollows: true)
            .overwriteFollows,
        isTrue);
    expect(options.settings, isFalse);
    expect(options.histories, isFalse);
    expect(options.shields, isFalse);
    expect(options.shieldPresets, isFalse);
    expect(options.accounts, isFalse);
    expect(options.accountSiteIds, isEmpty);
    bool included(String name) =>
        RemoteSyncWebDAVController.shouldRestoreLegacyFile(name, selection);
    expect(included('SimpleLive_follows.json'), isTrue);
    expect(included('SimpleLive_Tags.json'), isTrue);
    expect(included('SimpleLive_Settings.json'), isFalse);
    expect(included('SimpleLive_histories.json'), isFalse);
    expect(included('SimpleLive_douyin_account.json'), isFalse);
    expect(included('unknown.json'), isFalse);
  });

  test('按平台恢复账号不启用其他分类', () {
    final options = RemoteSyncWebDAVController.restoreProfileOptions(
      {WebDAVRestoreItem.douyin},
    );
    expect(options.accounts, isTrue);
    expect(options.accountSiteIds, {WebDAVRestoreItem.douyin.siteId});
    expect(options.follows || options.settings || options.histories, isFalse);
  });

  testWidgets('restore requires a selection and an overwrite confirmation',
      (tester) async {
    Get.testMode = true;
    addTearDown(Get.reset);
    final controller = Get.put<RemoteSyncWebDAVController>(_WebDAVController());
    await tester.pumpWidget(
      const GetMaterialApp(home: RemoteSyncWebDAVPage()),
    );
    expect(find.text('上传完整备份'), findsOneWidget);
    expect(find.textContaining('上传设置和个人数据，账号需另选'), findsOneWidget);

    await tester.tap(find.text('恢复到本地'));
    await tester.pumpAndSettle();
    expect(find.text('选择恢复范围'), findsOneWidget);

    expect(
        controller.restoreItems.where((item) => item.siteId != null), isEmpty);
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(controller.restoreItems.length, WebDAVRestoreItem.values.length);
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(controller.restoreItems, isEmpty);
    final disabledButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '请至少选择一项'),
    );
    expect(disabledButton.onPressed, isNull);
    await controller.doWebDAVRecovery();
    await tester.pumpAndSettle();
    expect(find.text('确认恢复到本地？'), findsNothing);

    await tester.tap(find.text('应用设置'));
    await tester.pumpAndSettle();
    expect(controller.restoreItems, {WebDAVRestoreItem.settings});
    await tester.tap(find.text('继续恢复（1 项）'));
    await tester.pumpAndSettle();
    expect(find.text('确认恢复到本地？'), findsOneWidget);
    final content = tester.widget<Text>(find.textContaining('可能被覆盖'));
    expect(content.data, endsWith('应用设置'));
    expect(content.data, isNot(contains('关注列表和标签')));

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('确认恢复到本地？'), findsNothing);
    expect(controller.lastRecoverTime.value, '--');
    expect(tester.takeException(), isNull);
  });
}
