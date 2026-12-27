import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassContainer;
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/follow_user/follow_tag_manager.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/modules/indexed/indexed_page.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/mine/mine_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_config_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';
import 'package:simple_live_app/widgets/status/ios_toast.dart';

import 'top_bar_host.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Tabs extends IndexedController {
  @override
  // ignore: must_call_super
  void onInit() {
    items.assignAll(Constant.allHomePages.values);
  }
}

class _WebDAV extends RemoteSyncWebDAVController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Follows extends FollowService {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _HistoryBox extends Fake implements Box<History> {
  final changes = StreamController<BoxEvent>.broadcast();

  @override
  Stream<BoxEvent> watch({dynamic key}) => changes.stream;
}

class _History extends DBService {
  final ids = ['123', '567'];
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  List<History> getHistores() => [
        for (final id in ids)
          History(
              id: id,
              siteId: Constant.kDouyu,
              roomId: id,
              userName: '主播$id',
              face: '',
              updateTime: DateTime(2026)),
      ];
}

void main() {
  late _Settings settings;
  late TopBarHost host;
  late List<MethodCall> panels;

  Future<void> mount(WidgetTester tester, Widget page) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    Get.testMode = true;
    settings = _Settings();
    Get.put<AppSettingsController>(settings);
    settings.iosNativeTabs.value = true;
    settings.glassMode.value = AppGlassMode.premium;
    final tabs = Get.put<IndexedController>(_Tabs());
    tabs.pages[tabs.index.value] = page;
    host = TopBarHost(tester);
    panels = [];
    host.messenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ios_tabs'),
      (call) async => call.method == 'configure' ? [0.0, 0.0, 83.0] : true,
    );
    for (final channel in ['ios_panel', 'ios_feedback', 'native_volume']) {
      host.messenger.setMockMethodCallHandler(
          MethodChannel('simple_live/$channel'), (call) async {
        panels.add(call);
        return false;
      });
    }
    await tester.pumpWidget(GetMaterialApp(
      builder: (_, child) =>
          IosGlassTheme(session: IosNativeTabs.session, child: child!),
      home: const IndexedPage(glassEnabled: false),
    ));
    await tester.pumpAndSettle();
    expect(IosNativeTabs.isReady, isTrue);
    expect(find.byKey(const ValueKey('root-bottom-navigation')), findsNothing);
  }

  tearDown(() {
    AppUpdateService.instance.updateAvailable.value = false;
    Get.reset();
  });

  testWidgets('原生底栏下我的页和角标更新不创建原生表', (tester) async {
    tester.view.physicalSize = const Size(390, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await mount(tester, const MinePage());
    for (final value in [true, false, true]) {
      AppUpdateService.instance.updateAvailable.value = value;
      await tester.pumpAndSettle();
    }
    final applies = host.calls.where((call) => call.method == 'apply');
    expect(IosNativeTabs.contentSession.value, isNull);
    expect(applies, isEmpty);
    expect(find.byType(ListTile), findsNWidgets(9));
    expect(find.byType(IosNativeList), findsNothing);
    expect(find.text('简简单单看直播'), findsOneWidget);
    expect(
        tester.widget<ListView>(find.byType(ListView)).padding!.vertical, 87);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('导航栏使用 UIKit，列表、表单、按钮和反馈均留在 Flutter', (tester) async {
    var changes = 0;
    await mount(
        tester,
        Scaffold(
          appBar: const PageBar('页面'),
          body: Column(children: [
            SettingsSwitch(
                title: '显示弹幕',
                subtitle: '开关说明',
                value: false,
                onChanged: (_) => changes++),
            IosGlassButton(
                action: IosAction('行内操作', 'star', () {}),
                fallback: const Text('行内操作')),
            const IosFeedback(message: '提示', fallback: Text('提示')),
            const GlassSurface(child: Text('筛选')),
            Expanded(
                child: IosNativeList(
              items: List.generate(500, (i) => {'id': '$i', 'label': '条目 $i'}),
              onEvent: (_, __, ___) {},
              fallback: const Text('列表'),
            )),
          ]),
        ));
    final result = await IosPanel.show(title: '编辑', kind: 'form');
    expect(result.handled, isFalse);
    expect(panels, isEmpty);
    expect(IosNativeList.available, isFalse);
    expect(find.byType(NativeTopBar), findsOneWidget);
    expect(host.state['title'], '页面');
    expect(host.state.containsKey('control'), isFalse);
    expect(find.byType(GlassContainer), findsNothing);
    for (final label in ['提示', '列表', '行内操作']) {
      expect(find.text(label), findsOneWidget);
    }
    final subtitle = find.text('开关说明');
    expect(tester.widget<Text>(subtitle).style!.color,
        Theme.of(tester.element(subtitle)).colorScheme.onSurfaceVariant);
    await tester.tap(find.text('显示弹幕'));
    expect(changes, 1);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('标签管理筛选期间禁止按局部索引排序，清空搜索后恢复拖动', (tester) async {
    final service = Get.put<FollowService>(_Follows());
    for (final tag in ['游戏', '音乐', '游戏二']) {
      service.followTagList.add(FollowUserTag(id: tag, tag: tag, userId: []));
    }
    await mount(
        tester,
        Scaffold(
            body: TextButton(
          onPressed: () => FollowTagManager.show(FollowUserController()),
          child: const Text('打开'),
        )));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byType(IosNativeList), findsNothing);
    await tester.enterText(find.byType(TextField), '游戏');
    await tester.pumpAndSettle();
    expect(find.text('音乐'), findsNothing);
    expect(find.text('游戏二'), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
    expect(host.calls, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('弹幕屏蔽按关键词搜索且不改变已保存的规则', (tester) async {
    await mount(tester, const Scaffold());
    settings.shieldList.assignAll(['过滤数字', '过滤广告']);
    Get.put(DanmuShieldController());
    Get.to(() => const DanmuShieldPage());
    await tester.pumpAndSettle();
    expect(find.byType(IosNativeList), findsNothing);
    expect(find.text('过滤广告'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '数字');
    await tester.pumpAndSettle();
    expect(find.text('过滤广告'), findsNothing);
    expect(find.text('过滤数字'), findsOneWidget);
    expect(settings.shieldList, contains('过滤广告'));
    expect(host.state['title'], '弹幕屏蔽');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('直播间历史面板在 Flutter 中搜索并选房', (tester) async {
    final box = _HistoryBox();
    addTearDown(box.changes.close);
    final db = _History()..historyBox = box;
    Get.put<DBService>(db);
    await mount(tester, const Scaffold());
    final room = LiveRoomController(
        pSite: Sites.allSites[Constant.kDouyu]!, pRoomId: '999');
    String? selected;
    final content = room.buildHistorySelection(
      onClose: () {},
      onSelected: (item, _) => selected = item.roomId,
    );
    Get.to(() => Scaffold(body: content));
    await tester.pumpAndSettle();
    expect(find.text('主播123'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '567');
    await tester.pumpAndSettle();
    expect(find.text('主播123'), findsNothing);
    db.ids.add('5678');
    box.changes.add(BoxEvent('5678', null, false));
    await tester.pumpAndSettle();
    expect(find.text('主播5678'), findsOneWidget);
    expect(find.text('主播123'), findsNothing);
    await tester.tap(find.text('主播567'));
    expect(selected, '567');
    Get.back();
    await tester.pumpAndSettle();
    expect(box.changes.hasListener, isFalse);
    expect(host.calls, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('切换原生导航或减少透明度时设置分组保持无底色、无描边', (tester) async {
    await mount(
        tester,
        const Scaffold(
            body: SettingsCard(
          child:
              GlassSurface(fallbackColor: Color(0x55112233), child: Text('内容')),
        )));
    final surfaces = find.descendant(
        of: find.byType(SettingsCard), matching: find.byType(Material));
    void expectFlatGroup() {
      final card = tester.widgetList<Material>(surfaces).first;
      expect(card.type, MaterialType.transparency);
      expect(card.color, isNull);
      expect(card.shape, isNull);
    }

    expectFlatGroup();
    expect(
        Theme.of(tester.element(find.byType(SettingsCard))).iosGlass, isNull);
    for (final enabled in [false, true]) {
      settings.iosNativeTabs.value = enabled;
      await tester.pumpAndSettle();
      expectFlatGroup();
    }
    final reduce = IosNativeTabs.reduceTransparency as ValueNotifier<bool>;
    addTearDown(() => reduce.value = false);
    reduce.value = true;
    await tester.pumpAndSettle();
    expectFlatGroup();
    expect(tester.widgetList<Material>(surfaces).last.color!.a, 1);
    expect(find.byType(GlassContainer), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('WebDAV 输入及切换导航偏好保留焦点和组合文本', (tester) async {
    Get.put<RemoteSyncWebDAVController>(_WebDAV());
    await mount(tester, const RemoteSyncWebDAVConfigPage());
    final field = find.byType(EditableText).at(1);
    await tester.showKeyboard(field);
    const edit = TextEditingValue(
        text: 'ceshi',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5));
    tester.testTextInput.updateEditingValue(edit);
    await tester.pump();
    final original = tester.state(field);
    for (final enabled in [false, true]) {
      settings.iosNativeTabs.value = enabled;
      await tester.pumpAndSettle();
      expect(tester.state(field), same(original));
      final input = tester.widget<EditableText>(field);
      expect(input.controller.value, edit);
      expect(input.focusNode.hasFocus, isTrue);
    }
    expect(
        host.calls
            .where((c) => c.method == 'apply')
            .every((c) => c.arguments['control'] == null),
        isTrue);
    debugDefaultTargetPlatformOverride = null;
  });
}
