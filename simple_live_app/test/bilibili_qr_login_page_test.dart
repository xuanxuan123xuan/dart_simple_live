import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_client.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_controller.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_page.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

const _pollInterval = Duration(seconds: 3);
const _openLogin = '打开扫码登录';

void main() {
  tearDown(Get.reset);

  testWidgets('expired authorization stops polling and offers a new QR',
      (tester) async {
    var generations = 0;
    final keys = <String>[];
    final adapter = _FixtureAdapter((request, _) {
      if (request.uri.path.endsWith('/generate')) {
        return _generated('key-${++generations}');
      }
      keys.add(request.queryParameters['qrcode_key'] as String);
      return _json({'code': 86038});
    });

    final controller = await _open(tester, adapter);
    await tester.pump(_pollInterval);
    await tester.pump();
    expect(find.text('二维码已失效'), findsOneWidget);
    expect(controller.qrcodeUrl.value, isEmpty);

    await tester.pump(const Duration(seconds: 10));
    expect(keys, ['key-1']);
    await tester.tap(find.text('刷新二维码'));
    await tester.pumpAndSettle();
    expect(controller.qrStatus.value, QRStatus.unscanned);
    await tester.pump(_pollInterval);
    await tester.pump();
    expect(keys, ['key-1', 'key-2']);

    Get.back<void>();
    await tester.pumpAndSettle();
    expect(adapter.closed, isTrue);
  });

  testWidgets('leaving during QR generation cancels it and keeps polling off',
      (tester) async {
    final pending = Completer<ResponseBody>();
    var requests = 0;
    var cancelled = false;
    final adapter = _FixtureAdapter((request, cancelFuture) {
      requests++;
      expect(request.uri.path, endsWith('/generate'));
      cancelFuture!.then((_) => cancelled = true);
      return pending.future;
    });

    final controller = await _open(tester, adapter, waitForQr: false);
    expect(controller.qrStatus.value, QRStatus.loading);
    Get.back<void>();
    await tester.pump();
    expect(cancelled, isTrue);

    pending.complete(_generated('late-key'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(controller.qrcodeUrl.value, isEmpty);
    expect(adapter.closed, isTrue);
    expect(find.text(_openLogin), findsOneWidget);
  });

  testWidgets('leaving during a callback cancels it before route disposal',
      (tester) async {
    final storage = Get.put<LocalStorageService>(_MemoryStorage());
    Get.put<BiliBiliAccountService>(_RecordingAccount());
    final pending = Completer<ResponseBody>();
    var pollCount = 0;
    var cancelled = false;
    final adapter = _FixtureAdapter((request, cancelFuture) {
      switch (request.uri.path) {
        case '/x/passport-login/web/qrcode/generate':
          return _generated('fixture');
        case '/x/passport-login/web/qrcode/poll':
          pollCount++;
          return _json({
            'code': 0,
            'url': 'https://passport.biligame.com/crossDomain',
          });
        case '/crossDomain':
          cancelFuture!.then((_) => cancelled = true);
          return pending.future;
        default:
          fail('Unexpected request: ${request.uri.path}');
      }
    });
    final controller = await _open(tester, adapter);
    await tester.pump(_pollInterval);
    await tester.pump(const Duration(seconds: 10));
    expect(pollCount, 1);

    Get.back<void>();
    await tester.pump();
    expect(cancelled, isTrue);
    expect(controller.qrcodeUrl.value, isEmpty);

    pending.complete(ResponseBody.fromString('', 200, headers: {
      'set-cookie': ['SESSDATA=late; Domain=biligame.com'],
    }));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(storage.getValue(LocalStorageService.kBilibiliCookie, ''), isEmpty);
    expect(adapter.closed, isTrue);
    expect(find.text(_openLogin), findsOneWidget);
  });

  testWidgets('authorized cookies are saved through the account service once',
      (tester) async {
    final storage = Get.put<LocalStorageService>(_MemoryStorage());
    final account = Get.put<BiliBiliAccountService>(_RecordingAccount())
        as _RecordingAccount;
    final adapter = _FixtureAdapter((request, _) {
      if (request.uri.path.endsWith('/generate')) {
        return _generated('fixture');
      }
      return _json({'code': 0},
          cookies: ['SESSDATA=fixture; Domain=bilibili.com']);
    });

    await _open(tester, adapter);
    await tester.pump(_pollInterval);
    await tester.pumpAndSettle();

    expect(storage.getValue(LocalStorageService.kBilibiliCookie, ''),
        'SESSDATA=fixture');
    expect(account.loadedCookies, ['SESSDATA=fixture']);
    expect(account.logined.value, isTrue);
    expect(adapter.closed, isTrue);
    expect(find.text(_openLogin), findsOneWidget);
  });
}

Future<BiliBiliQRLoginController> _open(
  WidgetTester tester,
  _FixtureAdapter adapter, {
  bool waitForQr = true,
}) async {
  final controller = BiliBiliQRLoginController(
    login: BilibiliQrLoginClient(dio: Dio()..httpClientAdapter = adapter),
  );
  await tester.pumpWidget(
    GetMaterialApp(
      home: Scaffold(
        body: TextButton(
          onPressed: () => Get.toNamed<void>(RoutePath.kBiliBiliQRLogin),
          child: const Text(_openLogin),
        ),
      ),
      getPages: [
        GetPage(
          name: RoutePath.kBiliBiliQRLogin,
          page: () => const BiliBiliQRLoginPage(),
          binding: BindingsBuilder.put(() => controller),
        ),
      ],
    ),
  );
  await tester.tap(find.text(_openLogin));
  await tester.pump();
  if (waitForQr) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
  return controller;
}

ResponseBody _generated(String key) =>
    _json({'url': 'https://passport.bilibili.com/qr', 'qrcode_key': key});

ResponseBody _json(Map<String, Object> data,
    {List<String> cookies = const []}) {
  return ResponseBody.fromString(jsonEncode({'code': 0, 'data': data}), 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        'set-cookie': cookies,
      });
}

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions, Future<void>?) respond;
  bool closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      respond(options, cancelFuture);

  @override
  void close({bool force = false}) => closed = true;
}

class _MemoryStorage extends LocalStorageService {
  final _values = <dynamic, dynamic>{};

  @override
  T getValue<T>(dynamic key, T defaultValue) =>
      _values[key] as T? ?? defaultValue;

  @override
  Future<void> setValue<T>(dynamic key, T value) async => _values[key] = value;
}

class _RecordingAccount extends BiliBiliAccountService {
  final loadedCookies = <String>[];

  @override
  Future<void> loadUserInfo() async {
    if (cookie.isNotEmpty) {
      loadedCookies.add(cookie);
    }
  }
}
