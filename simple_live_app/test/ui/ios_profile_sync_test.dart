import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/mine/mine_page.dart';
import 'package:simple_live_app/modules/sync/local_sync/sync_address_picker.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_config_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';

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
