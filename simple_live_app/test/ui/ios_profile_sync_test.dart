import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_page.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/mine/mine_page.dart';
import 'package:simple_live_app/modules/sync/local_sync/sync_address_picker.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_config_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';

import 'top_bar_host.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _WebDAVController extends RemoteSyncWebDAVController {
  (String, String, String)? submission;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void doWebDAVLogin(String uri, String user, String password) {
    submission = (uri, user, password);
  }
}

class _IndexedController extends IndexedController {
  @override
  // ignore: must_call_super
  void onInit() {
    items.assignAll(Constant.allHomePages.values);
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  IosNativeList list(WidgetTester tester) =>
      tester.widget<IosNativeList>(find.byType(IosNativeList));

  testWidgets('Mine rows include app info and react to update availability',
      (tester) async {
    final update = AppUpdateService.instance.updateAvailable;
    update.value = false;
    addTearDown(() => update.value = false);
    await tester.pumpWidget(GetMaterialApp(
      theme: ThemeData(
        listTileTheme: const ListTileThemeData(iconColor: Color(0xff584465)),
      ),
      home: const Scaffold(body: MinePage()),
      getPages: [
        GetPage(
          name: RoutePath.kAppUpdate,
          page: () => const Scaffold(body: Text('更新页面')),
        ),
      ],
    ));
    await tester.pumpAndSettle();

    final rows = list(tester).items;
    expect(rows.map((row) => row['id']), [
      'about',
      'history',
      'recordings',
      'accounts',
      'sync',
      'settings',
      'cache',
      'help',
      'update',
    ]);
    expect(rows.first['asset'], 'assets/images/logo.png');
    expect(list(tester).grouped, isFalse);
    expect(rows.first['subtitle'], '简简单单看直播');
    expect(rows.every((row) => row['disclosure'] == true), isTrue);
    const icons = [
      Remix.history_line,
      Icons.video_library_outlined,
      Remix.account_circle_line,
      Icons.devices,
      Remix.settings_3_line,
      Remix.delete_bin_6_line,
      Remix.question_line,
      Remix.refresh_line,
    ];
    for (final (index, icon) in icons.indexed) {
      final row = rows[index + 1];
      expect(row['iconTint'], 0xff584465);
      expect(row['iconFamily'], icon.fontFamily);
      expect(row['iconCode'], icon.codePoint);
      expect(row['symbol'], isNotEmpty);
    }
    expect(rows.singleWhere((row) => row['id'] == 'cache')['subtitle'],
        isA<String>());
    expect(rows.last['badge'], isFalse);
    update.value = true;
    await tester.pump();
    expect(list(tester).items.last['badge'], isTrue);

    list(tester).onEvent('update', 'tap', null);
    await tester.pumpAndSettle();
    expect(find.text('更新页面'), findsOneWidget);
  });

  testWidgets('我的页 iOS 回退使用深色品牌图和普通行，保留入口及底部空间', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(390, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(GetMaterialApp(
      theme: ThemeData.dark(),
      home: const Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            highContrast: true,
            padding: EdgeInsets.only(bottom: 83),
          ),
          child: MinePage(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(list(tester).items.first['asset'], 'assets/images/logo_dark.png');
    expect(list(tester).items[1].containsKey('iconTint'), isFalse);
    expect(find.byType(GlassSurface), findsNothing);
    expect(tester.getSize(find.byType(Image)), const Size.square(56));
    expect(tester.getTopLeft(find.byType(Image)).dx, 20);
    expect(tester.getTopLeft(find.text('Simple Live')).dx, 92);
    final first = tester.getCenter(find.text('观看记录'));
    expect(tester.getTopLeft(find.text('观看记录')).dx, 60);
    expect(tester.getCenter(find.text('录制文件')).dy - first.dy, 72);
    expect(tester.getCenter(find.text('检查更新')).dy - first.dy, 7 * 72);
    expect(find.byType(Divider), findsNWidgets(8));
    final cache = find.widgetWithText(ListTile, '清理缓存');
    expect(tester.widget<ListTile>(cache).subtitle, isNull);
    expect(find.byType(ListTile), findsNWidgets(9));
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(9));
    expect(list(tester).bottomInset, 83);
    expect(tester.getBottomLeft(find.text('检查更新')).dy, lessThan(950 - 83));
    debugDefaultTargetPlatformOverride = null;
  });

  test('缓存清理等短时反馈不创建额外的玻璃层', () {
    final source = File('ios/Runner/NativeTabsBridge.swift').readAsStringSync();
    final feedback = source.substring(source.indexOf('class NativeFeedback:'));
    expect(feedback, isNot(contains('UIVisualEffectView')));
    expect(feedback, isNot(contains('UIGlassEffect')));
  });

  testWidgets('我的页切走后不重发列表，返回时同步最新角标并复用原生视图', (tester) async {
    final host = TopBarHost(tester);
    final update = AppUpdateService.instance.updateAvailable;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      update.value = false;
    });
    final tabs = Get.put<IndexedController>(_IndexedController());
    final mine = tabs.items.indexWhere((item) => item.index == 3);
    tabs.pages[0] = const Text('首页');
    tabs.setIndex(mine);
    Get.put<AppSettingsController>(_Settings()).iosNativeTabs.value = true;
    const channel = MethodChannel('simple_live/ios_tabs');
    Map? bar;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'configure') return [0.0, 0.0, 83.0];
      if (call.method == 'applyState') bar = call.arguments as Map;
      return true;
    });
    await tester.pumpWidget(
        const GetMaterialApp(home: IndexedPage(glassEnabled: false, nativeContent: true)));
    await tester.pumpAndSettle();
    final page = host.state['page'];
    expect(host.state['active'], isTrue);
    expect(host.state['control']['items'], hasLength(9));
    expect(host.state['control']['grouped'], isFalse);
    expect(host.state['control']['panel'], isFalse);
    expect(host.state['control']['bottomInset'], 83);
    tabs.setIndex(0);
    await tester.pumpAndSettle();
    expect(host.state['active'], isFalse);
    host.calls.clear();
    for (final value in [true, false, true]) {
      update.value = value;
      await tester.pumpAndSettle();
      expect(bar!['badge'], value);
    }
    expect(host.calls.where((call) => call.method == 'apply'), isEmpty);
    tabs.setIndex(mine);
    await tester.pumpAndSettle();
    expect(host.calls.where((call) => call.method == 'apply'), hasLength(1));
    expect(host.state['page'], page);
    expect(host.state['active'], isTrue);
    expect((host.state['control']['items'] as List).last['badge'], isTrue);
    update.value = false;
    await tester.pumpAndSettle();
    expect((host.state['control']['items'] as List).last['badge'], isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('WebDAV native fields reach the existing login controller',
      (tester) async {
    final controller = _WebDAVController();
    Get.put<RemoteSyncWebDAVController>(controller);
    await tester.pumpWidget(
      const GetMaterialApp(home: RemoteSyncWebDAVConfigPage()),
    );
    await tester.pumpAndSettle();

    final form = list(tester);
    expect(
        form.items.singleWhere((row) => row['id'] == 'url')['keyboard'], 'url');
    expect(form.items.singleWhere((row) => row['id'] == 'password')['secure'],
        isTrue);
    form.onEvent('url', 'change', 'https://example.test/dav/');
    form.onEvent('username', 'change', 'test-user');
    form.onEvent('password', 'change', 'test-password');
    form.onEvent('login', 'tap', null);
    await tester.pump();
    expect(controller.submission, (
      'https://example.test/dav/',
      'test-user',
      'test-password',
    ));
  });

  testWidgets('native QR address selection supports cancel and exact selection',
      (tester) async {
    const tabsChannel = MethodChannel('simple_live/ios_tabs');
    const panelChannel = MethodChannel('simple_live/ios_panel');
    const first = '192.0.2.1:23234';
    const second = '192.0.2.2:23234';
    final messenger = tester.binding.defaultBinaryMessenger;
    final controller = Get.put<IndexedController>(_IndexedController());
    late Map presentation;
    messenger.setMockMethodCallHandler(tabsChannel,
        (call) async => call.method == 'configure' ? [0.0, 0.0, 0.0] : true);
    messenger.setMockMethodCallHandler(panelChannel, (call) async {
      if (call.method == 'present') presentation = call.arguments as Map;
      return true;
    });
    await tester.pumpWidget(GetMaterialApp(
      home: IosNativeTabs(
        nativeContent: true,
        enabled: true,
        controller: controller,
        builder: (context, _) => const Scaffold(),
      ),
    ));
    await tester.pumpAndSettle();

    Future<void> finish([String? choice]) async {
      await messenger.handlePlatformMessage(
        panelChannel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('finish', {
          'id': presentation['id'],
          'session': presentation['session'],
          'action': choice,
        })),
        (_) {},
      );
    }

    final cancelled = showSyncAddressPicker([first, second]);
    await tester.pump();
    expect(presentation['items'], [
      {'id': '0', 'label': first},
      {'id': '1', 'label': second},
    ]);
    await finish();
    expect(await cancelled, isNull);
    final selected = showSyncAddressPicker([first, second]);
    await tester.pump();
    await finish('1');
    expect(await selected, second);
  });
}
