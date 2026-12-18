import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/danmu_shield_preset.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_input_dialog.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';

class _Settings extends AppSettingsController {
  final savedNames = <String>[];
  String? importedJson;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<bool> saveShieldPreset(String name) async {
    savedNames.add(name);
    shieldPresetList.removeWhere((preset) => preset.name == name);
    shieldPresetList.add(
      DanmuShieldPreset(name: name, keywords: shieldList.toList(), users: []),
    );
    return true;
  }

  @override
  Future<bool> deleteShieldPreset(String name) async {
    shieldPresetList.removeWhere((preset) => preset.name == name);
    return true;
  }

  @override
  Future<bool> updateShieldList(String oldValue, String newValue) async {
    shieldList.remove(oldValue);
    shieldList.add(newValue);
    return true;
  }

  @override
  Future<bool> updateUserShieldList(
    String oldValue,
    String newValue, {
    String? siteId,
  }) async {
    userShieldGroups[siteId!] = [
      for (final value in userShieldGroups[siteId]!)
        value == oldValue ? newValue : value,
    ];
    return true;
  }

  @override
  Future<void> importShieldPresetJson(
    String content, {
    bool applyCurrent = true,
  }) async {
    jsonDecode(content);
    importedJson = content;
  }
}

void main() {
  late _Settings settings;
  late DanmuShieldController controller;

  setUp(() {
    Get.testMode = true;
    settings = _Settings();
    Get.put<AppSettingsController>(settings);
    controller = Get.put(DanmuShieldController());
  });
  tearDown(Get.reset);

  final input = find.descendant(
    of: find.byType(DanmuShieldInputDialog),
    matching: find.byType(TextField),
  );

  Future<void> openApp(WidgetTester tester, Widget home, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      GetMaterialApp(
        navigatorObservers: [FlutterSmartDialog.observer],
        builder: FlutterSmartDialog.init(),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String label) async {
    final button = find.text(label);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> finishToast(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('保存当前时校验名称，取消同名覆盖保留输入和原预设', (tester) async {
    settings.shieldList.add('当前关键词');
    settings.shieldPresetList.add(
      const DanmuShieldPreset(name: '已有', keywords: ['原关键词'], users: []),
    );
    await openApp(tester, const DanmuShieldPage(), const Size(800, 1000));
    await tapText(tester, '保存当前');

    await tester.enterText(input, '   ');
    await tapText(tester, '保存');
    expect(find.text('请输入预设名称'), findsOneWidget);
    expect(settings.savedNames, isEmpty);

    await tester.enterText(input, ' 已有 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('确认覆盖同名预设'), findsOneWidget);
    final confirmDialog = find.widgetWithText(AlertDialog, '确认覆盖同名预设');
    await tester.tap(
      find.descendant(of: confirmDialog, matching: find.text('取消')),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, ' 已有 ');
    expect(settings.shieldPresetList.single.keywords, ['原关键词']);
    expect(settings.savedNames, isEmpty);

    await tapText(tester, '保存');
    await tapText(tester, '覆盖保存');
    expect(input, findsNothing);
    expect(settings.savedNames, ['已有']);
    expect(settings.shieldPresetList.single.keywords, ['当前关键词']);
    await finishToast(tester);
  });

  testWidgets('编辑预设时原名覆盖需要确认，改为新名称后移除原预设', (tester) async {
    settings.shieldPresetList.add(
      const DanmuShieldPreset(name: '原名', keywords: [], users: []),
    );
    await openApp(tester, const DanmuShieldPage(), const Size(800, 1000));
    await tapText(tester, '编辑保存');
    await tapText(tester, '保存');
    expect(find.text('确认覆盖同名预设'), findsOneWidget);
    final confirmDialog = find.widgetWithText(AlertDialog, '确认覆盖同名预设');
    await tester.tap(
      find.descendant(of: confirmDialog, matching: find.text('取消')),
    );
    await tester.pumpAndSettle();

    await tester.enterText(input, '新名称');
    await tapText(tester, '保存');
    expect(input, findsNothing);
    expect(settings.savedNames, ['新名称']);
    expect(settings.shieldPresetList.single.name, '新名称');
    await finishToast(tester);
  });

  testWidgets('编辑关键词和用户名时保留空输入弹窗，修正后可提交', (tester) async {
    const global = AppSettingsController.kGlobalUserShieldSiteId;
    settings.shieldList.add('原标题');
    settings.userShieldGroups[global] = ['原用户'];
    await openApp(tester, const DanmuShieldPage(), const Size(800, 1000));

    await tapText(tester, '原标题');
    await tester.enterText(input, ' ');
    await tapText(tester, '保存');
    expect(find.text('请输入关键词'), findsOneWidget);
    expect(settings.shieldList, contains('原标题'));
    await tester.enterText(input, ' 新关键词 ');
    await tapText(tester, '保存');
    expect(settings.shieldList, contains('新关键词'));
    await finishToast(tester);

    await tapText(tester, '原用户');
    await tester.enterText(input, ' ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('请输入用户名'), findsOneWidget);
    expect(settings.userShieldGroups[global], ['原用户']);
    await tester.enterText(input, ' 新用户 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(settings.userShieldGroups[global], ['新用户']);
    await finishToast(tester);
  });

  testWidgets('键盘弹出时可滚动导入，JSON 有误保留内容，关闭后释放控制器', (tester) async {
    await openApp(
      tester,
      Scaffold(
        body: TextButton(
          onPressed: controller.importPresetText,
          child: const Text('打开导入'),
        ),
      ),
      const Size(360, 620),
    );
    await tapText(tester, '打开导入');
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.pumpAndSettle();
    await tester.enterText(input, '无效 JSON');
    await tapText(tester, '导入');
    expect(find.text('导入失败，请检查内容是否正确'), findsOneWidget);
    final textController = tester.widget<TextField>(input).controller!;
    expect(textController.text, '无效 JSON');
    expect(settings.importedJson, isNull);

    await tester.ensureVisible(input);
    await tester.enterText(input, '{"presets":[]}');
    await tapText(tester, '导入');
    expect(settings.importedJson, '{"presets":[]}');
    expect(input, findsNothing);
    expect(() => textController.addListener(() {}), throwsFlutterError);
    expect(tester.takeException(), isNull);
    await finishToast(tester);
  });
}
