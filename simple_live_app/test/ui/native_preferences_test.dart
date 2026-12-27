import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/danmu_shield_preset.dart';
import 'package:simple_live_app/modules/follow_user/follow_tag_manager.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';
import 'package:simple_live_app/modules/settings/settings_duration_picker.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

import 'top_bar_host.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void setDanmuSize(double value) => danmuSize.value = value;

  @override
  void setDanmuLineCount(int value) => danmuLineCount.value = value;
}

class _FollowService extends FollowService {
  Set<String> added = {};
  Set<String> removed = {};
  bool failMove = false;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> editFollowTags(Iterable<FollowUser> users,
      {Iterable<String> add = const [],
      Iterable<String> remove = const []}) async {
    added = add.toSet();
    removed = remove.toSet();
  }

  @override
  Future<void> reorderFollowTags(int from, int to) async {
    if (failMove) throw StateError('save failed');
    followTagList.insert(to, followTagList.removeAt(from));
  }
}

class _FollowController extends FollowUserController {
  @override
  void filterData() {}

  @override
  void handleError(Object exception, {bool showPageError = false}) {}
}

class _ShieldController extends DanmuShieldController {
  @override
  Future<bool> edit(String oldValue, String newValue) async {
    settingsController.shieldList
      ..remove(oldValue)
      ..add(newValue);
    return true;
  }
}

void main() {
  const panelChannel = MethodChannel('simple_live/ios_panel');
  late _Settings settings;
  late TopBarHost host;
  late List<Map> panels;

  setUp(() {
    Get.testMode = true;
    settings = _Settings();
    Get.put<AppSettingsController>(settings);
    panels = [];
  });
  tearDown(Get.reset);

  Future<void> mount(WidgetTester tester, Widget child,
      {bool failList = false}) async {
    host = TopBarHost(tester)..failCreate = failList;
    host.messenger.setMockMethodCallHandler(
      const MethodChannel('simple_live/ios_tabs'),
      (call) async => call.method == 'configure' ? [0.0, 60.0, 0.0] : true,
    );
    host.messenger.setMockMethodCallHandler(panelChannel, (call) async {
      if (call.method == 'present') panels.add(call.arguments as Map);
      return true;
    });
    final tabs = IndexedController()
      ..items.assignAll(Constant.allHomePages.values);
    await tester.pumpWidget(GetMaterialApp(
      navigatorObservers: [IosPanel.observer],
      home: IosNativeTabs(
        nativeContent: true,
        enabled: true,
        controller: tabs,
        builder: (_, __) => child,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<Object?> panelReply(String event, Map payload) async {
    const codec = StandardMethodCodec();
    final result = Completer<Object?>();
    await host.messenger.handlePlatformMessage(
      panelChannel.name,
      codec.encodeMethodCall(MethodCall(event, {...panels.last, ...payload})),
      (data) =>
          result.complete(data == null ? null : codec.decodeEnvelope(data)),
    );
    return result.future;
  }

  IosNativeList list(WidgetTester tester) =>
      tester.widget<IosNativeList>(find.byType(IosNativeList));

  Map<String, Object> row(WidgetTester tester, String id) =>
      list(tester).items.singleWhere((row) => row['id'] == id);

  Future<void> listEvent(
    WidgetTester tester,
    String id,
    String event, [
    Object? value,
  ]) async {
    await host.intent('list', {'row': id, 'type': event, 'value': value});
    await tester.pumpAndSettle();
  }

  testWidgets('duration uses native minutes, rejects zero and commits on save',
      (tester) async {
    var minutes = 35;
    await mount(
      tester,
      Scaffold(body: Builder(builder: (context) {
        return TextButton(
          onPressed: () async {
            final selected = await pickSettingsDuration(
              context,
              title: '自动更新间隔',
              minutes: minutes,
            );
            if (selected != null) minutes = selected;
          },
          child: const Text('打开'),
        );
      })),
    );
    await tester.tap(find.text('打开'));
    await tester.pump();
    expect(panels.single['title'], '自动更新间隔');
    expect((panels.single['items'] as List).single, {
      'id': 'minutes',
      'kind': 'duration',
      'label': '自动更新间隔',
      'value': 35,
    });
    expect(
      await panelReply('validate', {
        'values': {'minutes': 0}
      }),
      '请至少设置 1 分钟',
    );
    await panelReply('finish', {
      'values': {'minutes': 80}
    });
    await tester.pumpAndSettle();
    expect(minutes, 35);
    await tester.tap(find.text('打开'));
    await tester.pump();
    await panelReply('finish', {
      'action': 'save',
      'values': {'minutes': 80},
    });
    await tester.pumpAndSettle();
    expect(minutes, 80);
  });

  testWidgets('native player preferences update the live preview immediately',
      (tester) async {
    final updates = <DanmakuOption>[];
    var clearCount = 0;
    final preview = DanmakuController(
      onAddDanmaku: (_) {},
      onUpdateOption: updates.add,
      onPause: () {},
      onResume: () {},
      onClear: () => clearCount++,
    );
    await mount(
      tester,
      Scaffold(
        body: NativeDanmuSettingsView(
          view: const DanmuSettingsView(siteId: Constant.kBiliBili),
          inPanel: true,
          livePreview: () => preview,
        ),
      ),
    );
    expect(list(tester).actions.single['label'], '完成');
    expect(row(tester, 'siteDelay')['kind'], 'slider');
    expect(row(tester, 'dedupeMode')['kind'], 'segments');
    expect(row(tester, 'perSecond')['subtitle'], '不限');
    await listEvent(tester, 'size', 'change', 40.0);
    expect(settings.danmuSize.value, 40.0);
    expect(updates.last.fontSize, 40.0);
    await listEvent(tester, 'lines', 'change', 0.0);
    expect(settings.danmuLineCount.value, 0);
    expect(updates.last.hideScroll, isTrue);
    expect(clearCount, 1);
  });

  testWidgets('native batch tag selection retains mixed choices across search',
      (tester) async {
    final service = Get.put<FollowService>(_FollowService()) as _FollowService;
    final controller = _FollowController();
    service.followTagList.assignAll([
      FollowUserTag(id: 'game', tag: '游戏', userId: []),
      FollowUserTag(id: 'music', tag: '音乐', userId: []),
    ]);
    FollowUser user(String id, String tag) => FollowUser(
          id: id,
          roomId: id,
          siteId: Constant.kBiliBili,
          userName: id,
          face: '',
          addTime: DateTime(2026),
          tag: tag,
        );
    final users = [user('1', '游戏'), user('2', '全部')];
    final manager = FollowTagManager(controller: controller);
    await mount(
      tester,
      Scaffold(
        body: TextButton(
          onPressed: () => manager.pickForItems(users),
          child: const Text('打开'),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(row(tester, 'tag:game').containsKey('value'), isFalse);
    expect(row(tester, 'tag:game')['subtitle'], '1 / 2 人已使用');
    await listEvent(tester, 'tag:game', 'change', true);
    await listEvent(tester, '', 'search', '音乐');
    expect(list(tester).items.map((row) => row['id']), ['tag:music']);
    await listEvent(tester, 'tag:music', 'change', true);
    expect(service.added, isEmpty);
    await listEvent(tester, 'save', 'tap');
    expect(service.added, {'游戏', '音乐'});
    expect(service.removed, isEmpty);
  });

  testWidgets('native tag sorting reports a failed save and can retry',
      (tester) async {
    final service = Get.put<FollowService>(_FollowService()) as _FollowService;
    final controller = _FollowController();
    service.followTagList.assignAll([
      FollowUserTag(id: 'game', tag: '游戏', userId: []),
      FollowUserTag(id: 'music', tag: '音乐', userId: []),
    ]);
    await mount(
      tester,
      Scaffold(
        body: TextButton(
          onPressed: () => FollowTagManager.show(controller),
          child: const Text('打开'),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(row(tester, 'tag:game')['reorder'], isTrue);
    service.failMove = true;
    await listEvent(tester, 'tag:game', 'move', 1);
    expect(row(tester, 'sortError')['label'], '保存排序失败，请重试');
    expect(service.followTagList.first.id, 'game');
    service.failMove = false;
    await listEvent(tester, 'tag:game', 'move', 1);
    expect(service.followTagList.first.id, 'music');
    expect(
        list(tester).items.map((row) => row['id']), ['tag:music', 'tag:game']);
  });

  testWidgets('refused native tag list retains the Flutter picker and save',
      (tester) async {
    final service = Get.put<FollowService>(_FollowService()) as _FollowService;
    final controller = _FollowController();
    service.followTagList.add(FollowUserTag(id: 'game', tag: '游戏', userId: []));
    final user = FollowUser(
      id: '1',
      roomId: '1',
      siteId: Constant.kBiliBili,
      userName: '主播',
      face: '',
      addTime: DateTime(2026),
    );
    await mount(
      tester,
      Scaffold(
        body: TextButton(
          onPressed: () =>
              FollowTagManager(controller: controller).pickFor(user),
          child: const Text('打开'),
        ),
      ),
      failList: true,
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('设置标签'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, '游戏'));
    await tester.pumpAndSettle();
    expect(service.added, isEmpty);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(service.added, {'游戏'});
  });

  testWidgets('native shield search filters rules and edits a keyword',
      (tester) async {
    Get.put<DanmuShieldController>(_ShieldController());
    settings.shieldList.addAll(['过滤数字', '过滤广告']);
    settings.shieldPresetList.add(
      const DanmuShieldPreset(name: '数字预设', keywords: ['数字'], users: []),
    );
    await mount(tester, const DanmuShieldPage());
    list(tester).onEvent('', 'search', '数字');
    await tester.pumpAndSettle();
    expect(row(tester, 'preset:数字预设')['label'], '数字预设');
    expect(
        list(tester).items.any((row) => row['id'] == 'keyword:过滤广告'), isFalse);
    list(tester).onEvent('keyword:过滤数字', 'tap', null);
    await tester.pump();
    expect(panels.last['title'], '编辑关键词');
    await panelReply('finish', {
      'action': 'save',
      'values': {'draft': '过滤表情'}
    });
    await tester.pumpAndSettle();
    expect(settings.shieldList, {'过滤表情', '过滤广告'});
  });
}
