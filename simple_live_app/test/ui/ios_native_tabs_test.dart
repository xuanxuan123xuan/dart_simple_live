import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_navigation_layout.dart';
import 'package:simple_live_app/modules/indexed/indexed_page.dart';
import 'package:simple_live_app/modules/search/search_toolbar.dart';
import 'package:simple_live_app/routes/apple_menu_navigation.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/widgets/status/ios_toast.dart';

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

  Future<void> mount(WidgetTester tester, {bool enabled = true}) async {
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
      navigatorObservers: [menu, FlutterSmartDialog.observer],
      builder: FlutterSmartDialog.init(toastBuilder: IosToast.new),
      home: const IndexedPage(glassEnabled: false),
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

  testWidgets('native search syncs text and submits on a pushed route',
      (tester) async {
    await mount(tester);
    final query = TextEditingController(text: '初始');
    addTearDown(query.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    final updates = <MethodCall>[];
    final searches = <String>[];
    var mode = 0;
    var available = true;
    late MethodChannel field;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method == 'create') {
        expect(call.arguments['viewType'], 'simple_live/ios_search_field');
        field = MethodChannel(
            'simple_live/ios_search_field/${call.arguments["id"]}');
        messenger.setMockMethodCallHandler(field, (call) async {
          updates.add(call);
          return available;
        });
      }
      return null;
    });
    Future<void> edit(String method, String text) async {
      await messenger.handlePlatformMessage(
          field.name, codec.encodeMethodCall(MethodCall(method, text)), (_) {});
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
    await tester.pumpAndSettle();
    expect(getState()['visible'], false);
    final native = find.byType(UiKitView);
    final params = tester.widget<UiKitView>(native).creationParams as Map;
    expect(params['text'], '初始');
    expect(params['placeholder'], '搜点什么吧');
    expect(find.byType(TextField), findsNothing);
    await edit('changed', 'zhu');
    await edit('changed', '主播');
    expect(query.text, '主播');
    expect(updates, isEmpty);
    expect(searches, isEmpty);
    await tester.tap(find.text('房间'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('主播'));
    await tester.pumpAndSettle();
    expect(mode, 1);
    expect(query.text, '主播');
    expect(updates.last.method, 'blur');
    await edit('changed', '');
    expect(query.text, isEmpty);
    await edit('submit', '直播间');
    expect(searches, ['直播间']);
    query.text = '新关键词';
    await tester.pumpAndSettle();
    expect(updates.last.method, 'setText');
    expect(updates.last.arguments, '新关键词');
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    expect(searches, ['直播间', '新关键词']);
    available = false;
    query.text = '保留文字';
    await tester.pumpAndSettle();
    expect(native, findsNothing);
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
      'hide through detail, cancelled back gesture and blocking overlays',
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
    expect(getState()['visible'], false);
    await tester.pumpAndSettle();
    expect(getState()['visible'], true);
    SmartDialog.show(builder: (_) => const Text('blocked'));
    await tester.pumpAndSettle();
    expect(getState()['visible'], false);
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
    expect(getState()['visible'], true);
  });
}
