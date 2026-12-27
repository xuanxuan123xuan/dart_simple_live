import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderUiKitView;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show ProgressiveBlur;
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/modules/follow_user/follow_group_bar.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_navigation_layout.dart';
import 'package:simple_live_app/modules/indexed/indexed_page.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/modules/mine/account/kuaishou/web_login_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_page.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_player_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_tile_gesture_surface.dart';
import 'package:simple_live_app/modules/search/search_toolbar.dart';
import 'package:simple_live_app/routes/apple_menu_navigation.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';
import 'package:simple_live_app/modules/sync/profile_backup/profile_import_dialog.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_scroll_edge.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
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
    items.assignAll(Constant.allHomePages.values.toList().reversed);
    pages.assignAll(
        [for (final item in items) Center(child: Text('page-${item.index}'))]);
    index.value = 1;
  }
}

void main() {
  const channel = MethodChannel('simple_live/ios_tabs');
  const codec = StandardMethodCodec();
  final bar = find.byKey(const ValueKey('root-bottom-navigation'));
  final surface = find.byElementPredicate(
      (e) => e is RenderObjectElement && e.renderObject is RenderUiKitView);
  late AppSettingsController settings;
  late IndexedController tabs;
  late AppleMenuNavigation menu;
  late List<MethodCall> calls;
  late String session;
  late bool failUpdate;
  late bool supported;
  Completer<Object>? delayedConfigure;

  Map getState() =>
      calls.lastWhere((c) => c.method == 'applyState').arguments as Map;

  Future<void> mount(WidgetTester tester,
      {bool enabled = true, bool nativeContent = true}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    settings.iosNativeTabs.value = enabled;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'configure') {
        session = call.arguments['session'];
        if (delayedConfigure != null) return delayedConfigure!.future;
        return supported ? [0.0, 69.0, 0.0] : false;
      }
      return call.method != 'applyState' || !failUpdate;
    });
    await tester.pumpWidget(GetMaterialApp(
      navigatorObservers: [
        menu,
        FlutterSmartDialog.observer,
        IosPanel.observer
      ],
      builder: FlutterSmartDialog.init(toastBuilder: IosToast.new),
      home: IndexedPage(glassEnabled: false, nativeContent: nativeContent),
    ));
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;
  }

  Future<void> send(WidgetTester tester, String method, Map args) async {
    final call = MethodCall(method, {'session': session, ...args});
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name, codec.encodeMethodCall(call), (_) {});
    await tester.pumpAndSettle();
  }

  setUp(() {
    Get.testMode = true;
    settings = Get.put<AppSettingsController>(_Settings());
    tabs = Get.put<IndexedController>(_Tabs());
    menu = AppleMenuNavigation();
    calls = [];
    failUpdate = false;
    supported = true;
    delayedConfigure = null;
  });
  tearDown(() {
    AppUpdateService.instance.updateAvailable.value = false;
    Get.reset();
  });

  testWidgets('disabled and unsupported hosts keep the Flutter bar',
      (tester) async {
    supported = false;
    await mount(tester, enabled: false);
    expect(calls, isEmpty);
    expect(bar, findsOneWidget);
    settings.iosNativeTabs.value = true;
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['configure', 'dispose']);
    expect(bar, findsOneWidget);
    expect(find.text('page-2'), findsOneWidget);
  });

  testWidgets(
      'foreground retries a failed handshake once and ignores stale replies',
      (tester) async {
    supported = false;
    await mount(tester);
    final old = session;
    final stack = tester.element(find.byType(IndexedStack));
    supported = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(session, isNot(old));
    expect(bar, findsNothing);
    expect(tester.element(find.byType(IndexedStack)), same(stack));
    await send(
        tester, 'selectIntent', {'session': old, 'request': 1, 'id': 'follow'});
    expect(getState()['selected'], 'category');
    expect(calls.where((c) => c.method == 'configure'), hasLength(2));
  });

  testWidgets('turning native controls off cancels pending recovery',
      (tester) async {
    await mount(tester);
    failUpdate = true;
    await send(tester, 'selectIntent', {'request': 1, 'id': 'follow'});
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    failUpdate = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'configure'), hasLength(1));
    expect(bar, findsOneWidget);
  });

  testWidgets('native preference is independent of all Flutter glass modes',
      (tester) async {
    await mount(tester, enabled: false);
    for (final mode in AppGlassMode.values) {
      settings.glassMode.value = mode;
      for (final enabled in [true, false]) {
        settings.iosNativeTabs.value = enabled;
        await tester.pumpAndSettle();
        expect(IosPanel.available, enabled);
        expect(settings.glassMode.value, mode);
        expect(bar, enabled ? findsNothing : findsOneWidget);
      }
    }
  });

  const panels = MethodChannel('simple_live/ios_panel');
  Future<Object?> reply(WidgetTester tester, Map args,
      {String event = 'finish'}) async {
    Object? response;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        panels.name, codec.encodeMethodCall(MethodCall(event, args)), (data) {
      if (data != null) response = codec.decodeEnvelope(data);
    });
    await tester.pump();
    return response;
  }

  testWidgets('native confirmation completes once and ignores stale sessions',
      (tester) async {
    await mount(tester);
    final shown = <Map>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(panels,
        (call) async {
      if (call.method == 'present') shown.add(call.arguments as Map);
      return true;
    });
    var clears = 0;
    Future<void> clear() async {
      if (await Utils.showAlertDialog('清空观看记录？')) clears++;
    }

    final pending = clear();
    await tester.pump();
    await clear();
    expect(shown, hasLength(1));
    final key = shown.single;
    expect(key['kind'], 'alert');
    await reply(tester, {...key, 'session': 'old', 'action': 'confirm'});
    expect(clears, 0);
    await reply(tester, {...key, 'action': 'confirm'});
    await pending;
    final second = clear();
    await tester.pump();
    await reply(tester, {...key, 'action': 'confirm'});
    await reply(tester, shown.last);
    await second;
    expect(clears, 1);
  });

  testWidgets('form validation, tagged updates and route cleanup',
      (tester) async {
    await mount(tester);
    final messages = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(panels,
        (call) async {
      messages.add(call);
      return true;
    });
    final panel = IosPanel.show(
        title: '上限',
        tag: 'form',
        kind: 'form',
        validate: (values) => values['n'] == '0' ? null : '错误');
    await tester.pump();
    final key = messages.single.arguments as Map;
    for (final value in ['-1', '0']) {
      expect(
          await reply(
              tester,
              {
                ...key,
                'values': {'n': value}
              },
              event: 'validate'),
          value == '0' ? isNull : '错误');
    }
    await IosPanel.update('other', title: '忽略');
    await IosPanel.update('form', title: '变化');
    await IosPanel.dismiss('other');
    Get.key.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('next'))));
    await tester.pumpAndSettle();
    expect((await panel).action, isNull);
    expect(messages.map((m) => m.method), ['present', 'update', 'dismiss']);
  });

  testWidgets('only a refused presentation falls back to Flutter',
      (tester) async {
    await mount(tester);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(panels, (call) async => false);
    final answer = Utils.showAlertDialog('清空观看记录？');
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await answer, false);
  });

  testWidgets(
      'native import requires an explicit selection and excludes accounts by default',
      (tester) async {
    await mount(tester);
    late Map request;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(panels,
        (call) async {
      request = call.arguments as Map;
      return true;
    });
    const detail = ProfileCategoryInfo(count: 1, detail: '1 项');
    final pending = ProfileImportDialog.show(const ProfileInspection(
      kind: ProfilePackageKind.profile,
      payload: {},
      categories: {
        ProfileCategory.settings: detail,
        ProfileCategory.accounts: detail,
      },
    ));
    await tester.pump();
    final items = (request['items'] as List).cast<Map>();
    expect(items.singleWhere((i) => i['id'] == 'accounts')['value'], isFalse);
    expect(items.singleWhere((i) => i['id'] == 'overwrite')['value'], isFalse);
    expect(
        await reply(
            tester,
            {
              ...request,
              'values': {'unknown': true}
            },
            event: 'validate'),
        '请至少选择一项');
    await reply(tester, {
      ...request,
      'action': 'import',
      'values': {'settings': true, 'follows': true, 'overwrite': false}
    });
    final decision = await pending;
    expect(decision!.categories, {ProfileCategory.settings});
    expect(decision.overwrite, isFalse);
  });

  testWidgets(
      'missing acknowledgement closes the native request without a second dialog',
      (tester) async {
    await mount(tester);
    final delayed = Completer<bool>();
    final methods = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(panels,
        (call) async {
      methods.add(call.method);
      if (call.method == 'present') return delayed.future;
      return true;
    });
    final pending = Utils.showAlertDialog('确认删除？');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    delayed.complete(true);
    expect(await pending, isFalse);
    expect(methods, ['present', 'dismiss']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final room in [false, true]) {
    final title = room ? '直播间' : '关于 Simple Live';
    testWidgets('$title 顶栏随页面进出，转场期间不接受操作', (tester) async {
      await mount(tester);
      final host = TopBarHost(tester);
      final navigator = Get.key.currentState!;
      var taps = 0;
      final route = GetPageRoute<void>(
        transition: Transition.cupertino,
        page: () => Scaffold(
          appBar: room
              ? AdaptiveBar(
                  native: NativeTopBar(title: title, actions: [
                    BarAction('更多', 'ellipsis', () => taps++),
                  ]),
                  fallback: AppBar(title: Text(title)),
                )
              : PageBar(title),
          body: const SizedBox.expand(key: ValueKey('content')),
        ),
      );
      navigator.push(route);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(route.animation!.status, AnimationStatus.forward);
      expect(surface, findsOneWidget);
      final view = tester.renderObject(surface);
      expect(host.state['active'], isFalse);
      expect(host.state['title'], title);
      expect(tester.getTopLeft(find.byKey(const ValueKey('content'))).dy,
          host.height);
      await host.intent('back');
      await host.intent('0');
      expect(taps, 0);
      await tester.pumpAndSettle();
      expect(tester.renderObject(surface), same(view));
      expect(host.state['active'], isTrue);
      if (room) {
        await host.intent('0');
        expect(taps, 1);
      }
      await host.intent('back');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(route.animation!.status, AnimationStatus.reverse);
      expect(tester.renderObject(surface), same(view));
      expect(host.state['active'], isFalse);
      await tester.pumpAndSettle();
      expect(surface, findsNothing);
    });
  }

  testWidgets('native search syncs text and submits on a pushed route',
      (tester) async {
    await mount(tester);
    final query = TextEditingController(text: '初始');
    addTearDown(query.dispose);
    final host = TopBarHost(tester);
    final searches = <String>[];
    var mode = 0;
    Future<void> edit(String action, String text) async {
      await host.intent(action, {'text': text});
      await tester.pumpAndSettle();
    }

    Get.key.currentState!.push(CupertinoPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: StatefulBuilder(
            builder: (_, setState) => SearchToolbar(
              controller: query,
              mode: mode,
              onModeChanged: (value) => setState(() => mode = value),
              onSearch: () => searches.add(query.text),
              trailing: const SizedBox(width: 36),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(host.calls.where((call) => call.method == 'apply'), isEmpty);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpAndSettle();
    expect(getState()['visible'], false);
    expect(host.creation['text'], '初始');
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    final original = host.channel;
    final initialCalls = host.calls.length;
    await edit('edit', 'zhu');
    await edit('edit', '主播');
    expect(query.text, '主播');
    expect(host.calls, hasLength(initialCalls));
    expect(searches, isEmpty);
    await host.intent('mode.1');
    await tester.pumpAndSettle();
    expect(mode, 1);
    expect(query.text, '主播');
    expect(host.state['mode']['label'], '主播');
    expect(host.channel, original);
    await edit('edit', '');
    expect(query.text, isEmpty);
    await edit('submit', '直播间');
    expect(searches, ['直播间']);
    query.text = '新关键词';
    await tester.pumpAndSettle();
    expect(host.calls.last.method, 'setText');
    expect(host.calls.last.arguments['text'], '新关键词');
    await edit('submit', '新关键词');
    expect(searches, ['直播间', '新关键词']);
    host.available = false;
    query.text = '保留文字';
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '保留文字');
    await edit('submit', '过期事件');
    expect(searches, hasLength(2));
    Get.key.currentState!.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('enabling in settings waits for a usable native layout',
      (tester) async {
    await mount(tester, enabled: false);
    final navigator = Get.key.currentState!;
    navigator.push(CupertinoPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('settings'))));
    await tester.pumpAndSettle();
    delayedConfigure = Completer<Object>();
    settings.iosNativeTabs.value = true;
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(bar, findsOneWidget);
    expect(calls.map((c) => c.method), ['configure']);
    delayedConfigure!.complete([0, 69, 0]);
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(getState()['visible'], true);
    expect(getState()['selected'], 'category');
    expect(tester.getSize(find.byType(IndexedStack)).width, 800 - 69);
  });

  testWidgets(
      'timed out handshake cannot replace the fallback with a late reply',
      (tester) async {
    delayedConfigure = Completer<Object>();
    await mount(tester);
    expect(bar, findsOneWidget);
    await send(tester, 'layoutChanged', {
      'insets': [0, 0, 83]
    });
    await tester.pump(const Duration(seconds: 3));
    delayedConfigure!.complete([0, 0, 83]);
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['configure', 'dispose']);
    expect(bar, findsOneWidget);
  });

  testWidgets('stable IDs, repeat taps, old requests, menu and badge',
      (tester) async {
    await mount(tester);
    expect(bar, findsNothing);
    expect(calls.first.arguments['items'].map((e) => e['id']),
        ['user', 'category', 'follow', 'recommend']);
    expect(getState()['selected'], 'category');
    expect(getState()['visible'], true);
    final repeats = <dynamic>[];
    final listener = EventBus.instance
        .listen(EventBus.kBottomNavigationBarClicked, repeats.add);
    addTearDown(listener.cancel);
    await send(tester, 'selectIntent', {'request': 1, 'id': 'follow'});
    await send(tester, 'selectIntent', {'request': 2, 'id': 'follow'});
    await send(tester, 'selectIntent', {'request': 1, 'id': 'category'});
    await send(
        tester, 'selectIntent', {'request': 3, 'id': 'user', 'session': 'old'});
    expect(tabs.index.value, 2);
    expect(getState()['request'], 2);
    await menu.handle(const MethodCall('openHome'));
    await menu.handle(const MethodCall('openHome'));
    await tester.pumpAndSettle();
    expect(getState()['selected'], 'recommend');
    expect(repeats, [1]);
    AppUpdateService.instance.updateAvailable.value = true;
    await tester.pump();
    expect(getState()['badge'], true);
    expect(tester.binding.hasScheduledFrame, false);
  });

  testWidgets(
      'side and bottom insets, live switch and failed state preserve stack',
      (tester) async {
    await mount(tester);
    final stack = find.byType(IndexedStack);
    final original = tester.element(stack);
    expect(tester.getSize(stack).width, 800 - 69);
    await send(tester, 'layoutChanged', {
      'insets': [54, 0, 0]
    });
    expect(tester.getTopLeft(stack).dx, 54);
    await send(tester, 'layoutChanged', {
      'insets': [0, 0, 83]
    });
    expect(IndexedNavigationLayout.listBottom(tester.element(stack)), 91);
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    expect(bar, findsOneWidget);
    expect(calls.last.method, 'dispose');
    expect(IndexedNavigationLayout.listBottom(tester.element(stack)), 96);
    settings.iosNativeTabs.value = true;
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    failUpdate = true;
    await send(tester, 'selectIntent', {'request': 1, 'id': 'follow'});
    expect(bar, findsOneWidget);
    expect(tester.element(stack), same(original));
    expect(find.text('page-1'), findsOneWidget);
  });

  testWidgets('a visible toast follows native bottom tabs and route changes',
      (tester) async {
    await mount(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('simple_live/ios_feedback'), (call) async => false);
    SmartDialog.showToast('请求失败', displayTime: const Duration(seconds: 10));
    await tester.pumpAndSettle();
    final screenBottom = tester.getBottomLeft(find.byType(IndexedStack)).dy;
    double bottomGap() {
      final capsule = find.descendant(
        of: find.byType(IosToast),
        matching: find.byType(DecoratedBox),
      );
      return screenBottom - tester.getBottomLeft(capsule).dy;
    }

    expect(bottomGap(), 50); // Side bar only.
    await send(tester, 'layoutChanged', {
      'insets': [0, 0, 20]
    });
    expect(bottomGap(), 96); // Floating bar with only the safe area reported.
    await send(tester, 'layoutChanged', {
      'insets': [0, 0, 83]
    });
    expect(bottomGap(), greaterThanOrEqualTo(83 + 12));
    expect(getState()['visible'], isTrue);
    await send(tester, 'layoutChanged', {
      'insets': [0, 0, 110]
    });
    expect(bottomGap(), 122);

    final navigator = Get.key.currentState!;
    navigator.push(CupertinoPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('detail'))));
    await tester.pumpAndSettle();
    expect(getState()['visible'], isFalse);
    expect(bottomGap(), 50);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(bottomGap(), 122);
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    expect(bottomGap(), 50);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('请求失败'), findsNothing);
  });

  testWidgets(
      'keeps the bar during detail pop, cancelled back gesture and blocking overlays',
      (tester) async {
    await mount(tester);
    final navigator = Get.key.currentState!;
    navigator.push(CupertinoPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('detail'))));
    await tester.pumpAndSettle();
    expect(getState()['visible'], false);
    await send(tester, 'selectIntent', {'request': 1, 'id': 'user'});
    expect(tabs.index.value, 1);
    final swipe = await tester.startGesture(const Offset(2, 300));
    await swipe.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(navigator.userGestureInProgress, true);
    await swipe.cancel();
    await tester.pumpAndSettle();
    expect(getState()['visible'], false);
    navigator.pop();
    await tester.pump();
    expect(getState()['visible'], true);
    await tester.pumpAndSettle();
    expect(getState()['visible'], true);
    SmartDialog.show(builder: (_) => const Text('blocked'));
    await tester.pumpAndSettle();
    expect(getState()['visible'], false);
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
    expect(getState()['visible'], true);
  });

  Future<void> push(WidgetTester tester, Widget child) async {
    Get.key.currentState!.push(GetPageRoute<dynamic>(
      page: () => child,
      transition: Transition.cupertino,
      popGesture: true,
    ));
    await tester.pumpAndSettle();
  }

  test('原生内容列表与面板不额外创建玻璃材质', () {
    for (final name in ['NativeListView', 'NativePanel']) {
      final source = File('ios/Runner/$name.swift').readAsStringSync();
      expect(source, isNot(contains('UIGlassEffect(')), reason: name);
      expect(source, isNot(contains('.glass(')), reason: name);
      expect(source, isNot(contains('.prominentGlass(')), reason: name);
    }
  });

  test('播放器音量浮层用一层系统玻璃承载静音和滑杆，保留无障碍回退', () {
    final source = File('ios/Runner/NativeVolume.swift').readAsStringSync();
    expect('UIGlassEffect('.allMatches(source), hasLength(1));
    expect(source, contains('glass.contentView.addSubview(mute)'));
    expect(source, contains('glass.contentView.addSubview(slider)'));
    expect(source, contains('UIAccessibility.isReduceTransparencyEnabled'));
    expect(source, contains('NativeGlassAppearance.shared.highContrast'));
  });

  testWidgets('普通行内按钮不使用悬浮材质，保留操作回调', (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    var taps = 0;
    await push(
        tester,
        Scaffold(
          body: IosGlassButton(
            action: IosAction('增加', 'plus', () => taps++),
            fallback: const Text('备用'),
          ),
        ));
    expect(host.state['control']['floating'], isFalse);
    expect(host.state['control']['accent'], isA<int>());
    await host.intent('0');
    expect(taps, 1);
  });

  testWidgets('列表底色来自应用主题，面板形状与高对比度和玻璃模式独立', (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final contrast = false.obs;
    final theme = ThemeData(
      colorSchemeSeed: Colors.orange,
      cardColor: const Color(0x88443322),
      scaffoldBackgroundColor: const Color(0xffeef1fa),
    );
    Widget list() => Theme(
          data: theme,
          child: Obx(() => MediaQuery(
                data: MediaQueryData(highContrast: contrast.value),
                child: IosNativeList(
                  fallback: const Text('备用'),
                  items: const [],
                  onEvent: (_, __, ___) {},
                ),
              )),
        );
    Map control() => host.state['control'] as Map;
    await push(tester, Scaffold(body: list()));
    expect(control()['panel'], isFalse);
    expect(control()['grouped'], isTrue);
    expect(control()['background'], 0xffeef1fa);
    expect(control().containsKey('glass'), isFalse);
    for (final side in [true, false]) {
      final panel = IosListPanel.show<void>(
        Get.context!,
        side: side,
        child: list(),
      );
      await tester.pumpAndSettle();
      expect(control()['panel'], isTrue);
      expect(control()['background'], 0xff443322);
      expect(control()['accent'], theme.colorScheme.primary.toARGB32());
      expect(control().containsKey('glass'), isFalse);
      contrast.toggle();
      await tester.pumpAndSettle();
      expect(control()['contrast'], contrast.value);
      expect(control()['panel'], isTrue);
      Navigator.of(Get.context!).pop();
      await tester.pumpAndSettle();
      await panel;
    }
  });

  testWidgets('列表只改变布局宽度时不重发 500 行，数据更新仍同步', (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final width = 400.0.obs;
    final count = 500.obs;
    await push(
        tester,
        Scaffold(
          body: Obx(() => SizedBox(
                width: width.value,
                child: IosNativeList(
                  fallback: const Text('备用'),
                  items: [
                    for (var i = 0; i < count.value; i++)
                      {'id': 'room-$i', 'label': '直播间 $i'},
                  ],
                  onEvent: (_, __, ___) {},
                ),
              )),
        ));
    int updates() => host.calls.where((c) => c.method == 'apply').length;
    final initial = updates();
    expect((host.state['control']['items'] as List).length, 500);
    for (final size in [360.0, 320.0, 400.0]) {
      width.value = size;
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(NativeTopBar)).width, size);
    }
    expect(updates() - initial, 0);
    count.value++;
    await tester.pumpAndSettle();
    expect(updates() - initial, 1);
    expect((host.state['control']['items'] as List).length, 501);
  });

  testWidgets('原生列表保留连续输入，拒绝过期点击、错误行和重置前的文本', (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final revision = 0.obs;
    final received = <String>[];
    await push(
        tester,
        Scaffold(
            body: Obx(() => IosNativeList(
                  fallback: const Text('原列表'),
                  searchHint: '搜索',
                  actions: const [
                    {'id': 'save'}
                  ],
                  items: [
                    {
                      'id': 'form',
                      'kind': 'text',
                      'textRevision': revision.value
                    },
                    const {'id': 'disabled', 'enabled': false},
                    const {'id': 'preview', 'hold': true},
                    const {'id': 'range', 'kind': 'slider'},
                    const {
                      'id': 'choice',
                      'kind': 'segments',
                      'labels': ['一', '二']
                    },
                  ],
                  onEvent: (id, event, value) =>
                      received.add('$id/$event/$value'),
                ))));
    expect(host.state['control']['kind'], 'list');
    expect(find.text('原列表'), findsNothing);
    final old = host.state['version'];
    revision.value++;
    await tester.pumpAndSettle();
    Future<void> emit(String id, String event, [Map extra = const {}]) =>
        host.intent('list', {'row': id, 'type': event, ...extra});
    await emit('save', 'tap', {'version': old});
    await emit('save', 'tap', {'session': 'stale'});
    await emit('unknown', 'tap');
    await emit('disabled', 'tap');
    await emit('choice', 'change', {'value': 2});
    await emit(
        'form', 'change', {'textRevision': 0, 'value': '旧值', 'version': old});
    await emit('form', 'submit', {'textRevision': 0, 'value': '旧值'});
    expect(received, isEmpty);
    await emit('form', 'change', {'textRevision': 1, 'value': '新值'});
    await emit('range', 'change', {'value': 0.8, 'version': old});
    await emit('preview', 'holdStart');
    await emit('preview', 'holdEnd', {'version': old});
    await emit('save', 'tap');
    expect(received, [
      'form/change/新值',
      'range/change/0.8',
      'preview/holdStart/null',
      'preview/holdEnd/null',
      'save/tap/null',
    ]);
    host.available = false;
    revision.value++;
    await tester.pumpAndSettle();
    expect(find.text('原列表'), findsOneWidget);
  });

  testWidgets('列表创建失败保留原交互，按标签重复关闭不影响下一页', (tester) async {
    await mount(tester);
    TopBarHost(tester).failCreate = true;
    final panel = IosListPanel.show<void>(
      Get.context!,
      tag: 'playerSide',
      child: IosNativeList(
        fallback: const Text('备用列表'),
        items: const [],
        onEvent: (_, __, ___) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('备用列表'), findsOneWidget);
    await push(tester, const Scaffold(body: Text('新页面')));
    await IosPanel.dismiss('playerSide');
    await IosPanel.dismiss('playerSide');
    await tester.pumpAndSettle();
    await panel;
    expect(find.text('新页面'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    expect(find.text('备用列表'), findsNothing);
    expect(Get.key.currentState!.canPop(), isFalse);
  });

  testWidgets('全局提示跟随底栏并在关闭原生会话时撤销加载和提示', (tester) async {
    await mount(tester);
    const channel = MethodChannel('simple_live/ios_feedback');
    final feedback = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      feedback.add(call);
      return true;
    });
    SmartDialog.showToast('通知', displayTime: const Duration(seconds: 10));
    await tester.pumpAndSettle();
    final first = feedback.last.arguments;
    expect(first['kind'], 'toast');
    expect(first['session'], session);
    expect(first['bottom'], 50);
    await send(tester, 'layoutChanged', {
      'insets': [0, 0, 110]
    });
    expect(feedback.last.arguments['id'], first['id']);
    expect(feedback.last.arguments['bottom'], 122);
    final msg = '载入一'.obs;
    await push(
        tester,
        Scaffold(
            body: Obx(() => IosFeedback(
                message: msg.value,
                loading: true,
                fallback: const Text('原加载框')))));
    final loading =
        feedback.lastWhere((call) => call.arguments['kind'] == 'loading');
    expect(loading.arguments['id'], isNot(first['id']));
    msg.value = '载入二';
    await tester.pumpAndSettle();
    expect(feedback.last.arguments['id'], loading.arguments['id']);
    expect(feedback.last.arguments['message'], '载入二');
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    expect(find.text('原加载框'), findsOneWidget);
    expect(
        feedback
            .where((call) => call.method == 'hide')
            .map((call) => call.arguments['id']),
        unorderedEquals([first['id'], loading.arguments['id']]));
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
  });

  testWidgets('主题和高对比度同步到已挂载的原生会话', (tester) async {
    await mount(tester);
    final configured = calls.firstWhere((call) => call.method == 'configure');
    expect(configured.arguments['dark'], false);
    expect(configured.arguments['contrast'], false);
    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    Get.changeTheme(ThemeData.dark());
    await tester.pumpAndSettle();
    expect(getState()['dark'], true);
    expect(getState()['contrast'], true);
    expect(getState()['session'], session);
  });

  testWidgets('用户菜单仅处理当前房间的操作，跳过已变化的禁言状态', (tester) async {
    await mount(tester);
    final player = _Player();
    late Map sheet;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(panels,
        (call) async {
      if (call.method == 'present') sheet = call.arguments as Map;
      return true;
    });
    final pending = player.showUserActions(' 小明 ', messageContent: ' 消息 ');
    await tester.pump();
    expect(sheet['title'], '小明');
    Map item(String id) =>
        (sheet['items'] as List).singleWhere((row) => row['id'] == id);
    expect(item('restore')['enabled'], isFalse);
    expect(item('message')['subtitle'], '消息');
    await reply(tester, {...sheet, 'action': 'message'});
    await pending;
    expect(player.copied, ['消息']);
    final stale = player.showUserActions('小明');
    await tester.pump();
    player.rxRoomId.value = '2';
    await reply(tester, {...sheet, 'action': 'name'});
    await stale;
    expect(player.copied, ['消息']);
    final changed = player.showUserActions('小明');
    await tester.pump();
    player.tempMutedUsers.add('小明');
    await reply(tester, {...sheet, 'action': 'mute'});
    await changed;
    expect(player.tempMutedUsers, contains('小明'));
  });

  testWidgets('减少透明度仅跟随当前 iOS 会话', (tester) async {
    await mount(tester);
    await send(tester, 'accessibilityChanged', {'reduceTransparency': true});
    expect(IosNativeTabs.reduceTransparency.value, isTrue);
    await send(tester, 'accessibilityChanged',
        {'session': 'old', 'reduceTransparency': false});
    expect(IosNativeTabs.reduceTransparency.value, isTrue);
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    expect(IosNativeTabs.reduceTransparency.value, isFalse);
  });

  testWidgets('关注标题下的内容渐进模糊，滚动和切换多选不改变模糊范围', (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final title = '关注'.obs;
    await push(
        tester,
        Builder(
            builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(padding: const EdgeInsets.only(top: 47)),
                  child: Scaffold(
                    extendBodyBehindAppBar: true,
                    appBar: AdaptiveBar(
                      native: Obx(
                          () => NativeTopBar(back: false, title: title.value)),
                      fallback: AppBar(title: const Text('关注')),
                    ),
                    body: IosScrollEdge.title(
                      child: ListView.builder(
                        controller: scroll,
                        itemCount: 60,
                        itemExtent: 52,
                        itemBuilder: (_, i) => Text('主播 $i'),
                      ),
                    ),
                  ),
                )));
    final edge = find.byType(ProgressiveBlur);
    final area = tester.getRect(edge);
    expect(area, Rect.fromLTWH(0, 0, 800, 47 + host.height + 10));
    expect(find.byType(IosTopFade), findsNothing);
    final tint = tester.widget<DecoratedBox>(find.descendant(
        of: find.byType(IosScrollEdge), matching: find.byType(DecoratedBox)));
    final gradient = (tint.decoration as BoxDecoration).gradient!;
    expect(gradient.colors.every((color) => color.a < 1), isTrue);
    expect(gradient.colors.last.a, 0);
    await tester.dragFrom(Offset(200, area.bottom + 14), const Offset(0, -95));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    expect(tester.getRect(edge), area);
    for (final text in ['已选 3', '同屏（2）']) {
      title.value = text;
      await tester.pumpAndSettle();
      expect(host.state['title'], text);
      expect(tester.getRect(edge), area);
    }
    await send(tester, 'accessibilityChanged', {'reduceTransparency': true});
    expect(edge, findsNothing);
    expect(find.byType(IosTopFade), findsOneWidget);
    await send(tester, 'accessibilityChanged', {'reduceTransparency': false});
    expect(tester.getRect(edge), area);
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    expect(edge, findsNothing);
  });

  testWidgets('平台选择器下方直接透出页面，只在系统状态栏内渐隐', (tester) async {
    await mount(tester);
    final inset = 47.0.obs;
    await push(tester, Obx(() {
      final system = EdgeInsets.only(top: inset.value);
      return MediaQuery(
        data: MediaQueryData(padding: system, viewPadding: system),
        child: Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(),
          body: IosScrollEdge.sites(
            statusBarHeight: system.top,
            child: const SizedBox.expand(),
          ),
        ),
      );
    }));
    expect(find.byType(IosTopFade), findsNothing);
    expect(tester.getRect(find.byType(ProgressiveBlur)).bottom, inset.value);
    inset.value = 0;
    await tester.pumpAndSettle();
    expect(find.byType(ProgressiveBlur), findsNothing);
    expect(find.byType(IosTopFade), findsNothing);
  });

  testWidgets('分段选择拒绝错误标识和过期事件，失效后回退', (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final selected = 0.obs;
    await push(
        tester,
        Scaffold(
            body: Obx(() => IosSegments(
                  items: const [
                    IosSegment('all', '全部'),
                    IosSegment('live', '直播中')
                  ],
                  selectedIndex: selected.value,
                  onSelected: (index) => selected.value = index,
                  fallback: const Text('回退'),
                ))));
    final initial = host.state['version'];
    await host.intent('select', {'index': 1, 'id': 'all'});
    expect(selected.value, 0);
    await host.intent('select', {'index': 1, 'id': 'live'});
    await tester.pumpAndSettle();
    expect(selected.value, 1);
    await host.intent('select', {'index': 0, 'id': 'all', 'version': initial});
    expect(selected.value, 1);
    host.available = false;
    selected.value = 0;
    await tester.pumpAndSettle();
    expect(find.text('回退'), findsOneWidget);
  });

  testWidgets('关注排序使用原生菜单，选中状态同步，通道失效后保留玻璃菜单', (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final sort = FollowSort.defaultOrder.obs;
    await push(
        tester,
        Scaffold(
            body: Obx(() => FollowGroupBar(
                  group: FollowGroupMode.tag,
                  sort: sort.value,
                  onGroupChanged: (_) {},
                  onSortChanged: (value) => sort.value = value,
                ))));
    List options() => host.state['inlineMenu']['children'] as List;
    expect(host.state['inlineMenu']['label'], '排序');
    expect(options().map((e) => e['label']),
        ['默认排序', '关注时间', '名称', '平台', '直播状态', '最近观看']);
    expect(options().first['selected'], isTrue);
    expect(find.byTooltip('排序'), findsNothing);
    final native = find
        .byWidgetPredicate((w) => w is NativeTopBar && w.inlineMenu != null);
    final groups = find.byType(IosSegments);
    expect(tester.widget<IosSegments>(groups).selectedIndex, 2);
    expect(
        tester.getRect(native).left, greaterThan(tester.getRect(groups).right));
    expect(
        tester.getCenter(native).dy, closeTo(tester.getCenter(groups).dy, .5));
    await host.intent(options().last['id']);
    await tester.pumpAndSettle();
    expect(sort.value, FollowSort.watched);
    expect(options().singleWhere((e) => e['selected'])['label'], '最近观看');
    host.available = false;
    sort.value = FollowSort.live;
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('排序'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('名称'));
    await tester.pumpAndSettle();
    expect(sort.value, FollowSort.name);
  });

  testWidgets('inline history search retains the latest edit on fallback',
      (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final edits = <String>[];
    await push(
        tester,
        Scaffold(
          body: IosSearchInput(
            placeholder: '搜索主播',
            initialText: '历史',
            onChanged: edits.add,
          ),
        ));
    expect(host.state['control']['kind'], 'search');
    expect(host.state['control']['text'], '历史');
    await host.intent('edit', {'text': '中文主播'});
    await host.intent('submit', {'text': '中文主播'});
    expect(edits, ['中文主播']);
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '中文主播');
  });

  testWidgets('GetX swipe cancellation, modal barriers and stale intents',
      (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    var taps = 0;
    final page = Scaffold(
      appBar: PageBar('详情', actions: [
        BarAction('操作', 'plus', () => taps++, icon: Icons.add),
        const BarAction('保存', 'square.and.arrow.down', null,
            icon: Icons.save, busy: true, showLabel: true),
      ]),
      body: const SizedBox.expand(key: ValueKey('body')),
    );
    await push(tester, page);
    expect(host.state['actions'][1]['busy'], isTrue);
    expect(host.state['actions'][1]['showLabel'], isTrue);
    expect(host.state['actions'][1]['enabled'], isFalse);
    expect(find.byType(AppBar), findsNothing);
    expect(tester.getTopLeft(find.byKey(const ValueKey('body'))).dy, 48);
    await host.intent('0', {'session': 'old'});
    await host.intent('0', {'version': 0});
    await host.intent('0', {'page': -1});
    await host.intent('1');
    expect(taps, 0);
    await host.intent('0');
    await host.intent('0', {'event': host.event - 1});
    expect(taps, 1);
    SmartDialog.show(builder: (_) => const Text('阻断'));
    await tester.pumpAndSettle();
    await host.intent('back');
    await host.intent('0');
    expect(taps, 1);
    expect(host.state['active'], false);
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
    final view = tester.renderObject(surface);
    final swipe = await tester.startGesture(const Offset(2, 300));
    await swipe.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(Get.key.currentState!.userGestureInProgress, true);
    expect(tester.renderObject(surface), same(view));
    expect(host.state['active'], isFalse);
    await host.intent('back');
    await swipe.cancel();
    await tester.pumpAndSettle();
    expect(tester.renderObject(surface), same(view));
    expect(host.state['active'], isTrue);
    await host.intent('0');
    expect(taps, 2);
    final firstId = host.state['page'];
    await push(tester, page);
    expect(host.state['page'], isNot(firstId));
    await host.intent('back');
    await host.intent('back');
    await tester.pumpAndSettle();
    expect(Get.key.currentState!.canPop(), true);
    expect(find.byType(NativeTopBar), findsOneWidget);
    await tester.dragFrom(const Offset(2, 300), const Offset(680, 0));
    await tester.pumpAndSettle();
    expect(Get.key.currentState!.canPop(), false);
    await host.intent('0');
    expect(taps, 2);
  });

  testWidgets(
      'creation error and stale layout replies recover on a live session change',
      (tester) async {
    await mount(tester);
    final host = TopBarHost(tester)..failCreate = true;
    final title = '初始'.obs;
    await push(
        tester,
        Scaffold(
          appBar: AdaptiveBar(
              fallback: AppBar(title: const Text('回退')),
              native: Obx(() => NativeTopBar(title: title.value))),
          body: const SizedBox.expand(key: ValueKey('body')),
        ));
    expect(find.text('回退'), findsOneWidget);
    final body = tester.element(find.byKey(const ValueKey('body')));
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    host.failCreate = false;
    settings.iosNativeTabs.value = true;
    await tester.pumpAndSettle();
    expect(find.text('回退'), findsNothing);
    final pending = host.delay = Completer<Object>();
    title.value = '旧版本';
    await tester.pumpAndSettle();
    title.value = '新版本';
    host.height = 44;
    await tester.pumpAndSettle();
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(host.state['title'], '新版本');
    expect(tester.getTopLeft(find.byKey(const ValueKey('body'))).dy, 44);
    expect(find.text('回退'), findsNothing);
    settings.iosNativeTabs.value = false;
    await tester.pumpAndSettle();
    expect(find.text('回退'), findsOneWidget);
    expect(tester.element(find.byKey(const ValueKey('body'))), same(body));
    await host.intent('back');
    expect(Get.key.currentState!.canPop(), true);
  });

  testWidgets('login cleanup serializes back and automatic completion',
      (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final login = _Login();
    await push(tester, Builder(builder: (context) {
      login.loginRoute = ModalRoute.of(context);
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) login.requestClose();
        },
        child: const Scaffold(appBar: PageBar('登录')),
      );
    }));
    expect(login.loginRoute!.popGestureEnabled, false);
    await host.intent('back');
    unawaited(login.requestClose(saved: true));
    expect(login.attempts, 1);
    login.ready.complete(false);
    await tester.pumpAndSettle();
    expect(login.loginRoute!.isCurrent, true);
    login.ready = Completer<bool>();
    unawaited(login.requestClose(saved: true));
    await host.intent('back');
    expect(login.attempts, 2);
    login.ready.complete(true);
    await tester.pumpAndSettle();
    expect(Get.key.currentState!.canPop(), false);
  });

  MultiRoomController createRooms(int count) {
    final rooms = Get.put<MultiRoomController>(_Rooms());
    rooms.rooms.assignAll([
      for (var i = 0; i < count; i++)
        MultiRoomItem(
            site: Sites.allSites[Constant.kBiliBili]!,
            roomId: '$i',
            userName: '多开直播间的长主播名称$i',
            face: ''),
    ]);
    return rooms;
  }

  testWidgets('multi-room tile controls clear the shared native bar',
      (tester) async {
    await mount(tester, nativeContent: false);
    TopBarHost(tester).height = kToolbarHeight;
    final rooms = createRooms(3);
    rooms.mainSubLayout.value = true;
    await push(tester, const MultiRoomPage());
    final tiles = find.byType(MultiRoomTileGestureSurface);
    final pins = find.byTooltip('设为主画面');
    final barBottom = tester.getBottomLeft(surface).dy;
    expect(tester.getTopLeft(pins.first).dy, greaterThanOrEqualTo(barBottom));
    expect(tester.getTopLeft(find.text('重连弹幕').first).dy,
        greaterThanOrEqualTo(barBottom));
    final lowerPin = tester.getRect(pins.last);
    final video = tester.getRect(tiles.first);
    expect(
        tester.getTopRight(find.text('线路1').at(1)).dx,
        lessThanOrEqualTo(
            tester.getTopLeft(find.byType(MultiRoomTileActionBar).at(1)).dx));

    Future<void> tapTile(int index) async {
      await tester.tap(tiles.at(index));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    await tapTile(1);
    expect(rooms.showOverlay.value, isFalse);
    expect(tester.getTopLeft(pins.first).dy, lessThan(barBottom));
    expect(tester.getRect(pins.last), lowerPin);
    expect(tester.getRect(tiles.first), video);

    // The next tile still has its own controls. Tapping it should restore both.
    await tapTile(0);
    final player = rooms.playerFor(rooms.rooms.first);
    expect(rooms.showOverlay.value, isTrue);
    expect(player.showTileControls.value, isTrue);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(player.showTileControls.value, isFalse);
    expect(rooms.showOverlay.value, isTrue);
    await tapTile(0);
    expect(rooms.showOverlay.value, isTrue);
    expect(player.showTileControls.value, isTrue);
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(rooms.showOverlay.value, isFalse);
    expect(tester.getTopLeft(pins.first).dy, lessThan(barBottom));
  });

  testWidgets('multi-room bar and pin ease together even when reversed',
      (tester) async {
    await mount(tester, nativeContent: false);
    final host = TopBarHost(tester);
    final rooms = createRooms(2);
    await push(tester, const MultiRoomPage());
    final pin = find.byTooltip('设为主画面').first;
    double pinY() => tester.getTopLeft(pin).dy;
    double gap() => pinY() - tester.getBottomLeft(surface).dy;
    final initial = pinY();
    final clearance = gap();

    rooms.toggleOverlay();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(host.state['active'], isFalse);
    expect(initial - pinY(), inExclusiveRange(0, kToolbarHeight / 4));
    expect(gap(), closeTo(clearance, 0.1));
    await tester.pump(const Duration(milliseconds: 60));
    final halfway = pinY();
    expect(initial - halfway, closeTo(kToolbarHeight / 2, 0.1));
    expect(gap(), closeTo(clearance, 0.1));

    rooms.toggleOverlay();
    await tester.pump();
    expect(pinY(), closeTo(halfway, 0.1));
    await tester.pump(const Duration(milliseconds: 120));
    expect(pinY(), inExclusiveRange(halfway, initial));
    expect(gap(), closeTo(clearance, 0.1));
    await tester.pumpAndSettle();
    expect(pinY(), initial);
    expect(host.state['active'], isTrue);
    rooms.toggleOverlay();
    await tester.pumpAndSettle();
  });

  testWidgets('native multi-room buttons and chat stay below the top bar',
      (tester) async {
    await mount(tester);
    TopBarHost(tester);
    final rooms = createRooms(2);
    settings.multiRoomShowChatPanel.value = true;
    await push(tester, const MultiRoomPage());
    final topBar = find.byWidgetPredicate((w) => w is NativeTopBar && w.overlay);
    final barBottom = tester.getBottomLeft(topBar).dy;
    final pins = find.byWidgetPredicate(
        (w) => w is IosGlassButton && w.action.symbol == 'pin');
    expect(tester.getTopLeft(find.byType(IosSegments)).dy,
        greaterThanOrEqualTo(barBottom));
    expect(tester.getTopLeft(pins.first).dy, greaterThanOrEqualTo(barBottom));

    settings.multiRoomShowChatPanel.value = false;
    await tester.pumpAndSettle();
    expect(pins, findsNWidgets(2));
    expect(tester.getTopLeft(pins.first).dy, greaterThanOrEqualTo(barBottom));
    rooms.focusedRoomKey.value = rooms.rooms.last.key;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(pins).dy, greaterThanOrEqualTo(barBottom));
  });

  testWidgets('multi-room back exits focus first and hides after eight seconds',
      (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final rooms = Get.put<MultiRoomController>(_Rooms());
    rooms.focusedRoomKey.value = 'live';
    await push(tester, const MultiRoomPage());
    expect(host.state['backLabel'], '退出聚焦');
    await host.intent('back');
    await tester.pumpAndSettle();
    expect(rooms.focusedRoomKey.value, isNull);
    expect(Get.key.currentState!.canPop(), true);
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(rooms.showOverlay.value, false);
    expect(host.state['active'], false);
    await host.intent('back');
    expect(Get.key.currentState!.canPop(), true);
    await tester.tapAt(const Offset(350, 350));
    await tester.pumpAndSettle();
    expect(rooms.showOverlay.value, true);
    await host.intent('back');
    await tester.pumpAndSettle();
    expect(Get.key.currentState!.canPop(), false);
    rooms.toggleOverlay();
  });

  testWidgets('fullscreen lock drops late taps, exit leaves the room mounted',
      (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    final player = _Player();
    Get.put<LiveRoomController>(player);
    player.fullScreenState.value = true;
    player.showControlsState.value = true;
    await push(tester, const _Room());
    expect(host.state['backLabel'], '退出全屏');
    await host.intent('0');
    expect(player.shots, 1);
    player.lockControlsState.value = true;
    await host.intent('0');
    await tester.pumpAndSettle();
    expect(host.state['active'], false);
    expect(player.shots, 1);
    player.lockControlsState.value = false;
    await tester.pumpAndSettle();
    await host.intent('back');
    await host.intent('back');
    await tester.pumpAndSettle();
    expect(player.exits, 1);
    expect(player.cancelled, 0);
    expect(Get.key.currentState!.canPop(), true);
    expect(host.state['title'], '普通直播间');
    await host.intent('back');
    await tester.pumpAndSettle();
    expect(player.cancelled, 1);
    expect(Get.key.currentState!.canPop(), false);
  });

  testWidgets('a late layout cannot override a newer size or route',
      (tester) async {
    await mount(tester);
    final host = TopBarHost(tester);
    await push(
        tester,
        const Scaffold(
            appBar: PageBar('标题'),
            body: SizedBox.expand(key: ValueKey('body'))));
    Future<void> layout(int version, double height) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          host.channel.name,
          codec.encodeMethodCall(MethodCall('layout', {
            'session': session,
            'page': host.state['page'],
            'version': version,
            'height': height,
          })),
          (_) {});
      await tester.pumpAndSettle();
    }

    final version = host.state['version'] as int;
    await layout(version, 45);
    await layout(version - 1, 56);
    expect(tester.getTopLeft(find.byKey(const ValueKey('body'))).dy, 45);
    expect(Get.key.currentState!.canPop(), true);
  });
}

class _Login extends KuaishouWebLoginController {
  int attempts = 0;
  Completer<bool> ready = Completer<bool>();

  @override
  Future<bool> prepareToClose() {
    attempts++;
    return ready.future;
  }
}

class _Rooms extends MultiRoomController {
  _Rooms() : super(const []);
  final _players = <String, MultiRoomPlayerController>{};
  @override
  MultiRoomPlayerController playerFor(MultiRoomItem item) =>
      _players.putIfAbsent(
          item.key,
          () => MultiRoomPlayerController(item, initialShowDanmaku: false)
            ..loading.value = false
            ..liveStatus.value = true
            ..danmakuError.value = '连接失败'
            ..qualityInfo.value = '原画'
            ..lineInfo.value = '线路1');
  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  // ignore: must_call_super
  void onClose() {}
}

class _Player extends LiveRoomController {
  _Player() : super(pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: '1');
  final copied = <String>[];
  @override
  void copyUserName(String userName) => copied.add(userName);
  @override
  void copyMessageContent(String message) => copied.add(message);
  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  // ignore: must_call_super
  void onClose() {}

  int cancelled = 0;
  @override
  Future<void> cancelAutoPipOnLeave() async {
    cancelled++;
  }

  int exits = 0;
  int shots = 0;
  @override
  Future<void> exitPlayerWindowMode() async {
    exits++;
    fullScreenState.value = false;
  }

  @override
  Future<void> saveScreenshot() async {
    shots++;
  }
}

class _Room extends LiveRoomPage {
  const _Room();

  @override
  Widget buildMediaPlayer() => Stack(children: [
        const SizedBox.expand(),
        buildFullTopBar(controller, padding: EdgeInsets.zero),
      ]);

  @override
  Widget buildPageUI() => const Scaffold(appBar: PageBar('普通直播间'));
}
