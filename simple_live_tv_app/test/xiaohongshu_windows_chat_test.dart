import 'dart:ui' show AppExitResponse;

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_desktop/simple_live_desktop.dart';
import 'package:simple_live_tv_app/services/local_storage_service.dart';
import 'package:simple_live_tv_app/services/xiaohongshu_account_service.dart';
import 'package:simple_live_tv_app/services/xiaohongshu_windows_chat_service.dart';

class _Storage extends LocalStorageService {
  @override
  T getValue<T>(dynamic key, T defaultValue) => defaultValue;
  @override
  Future<void> setValue<T>(dynamic key, T value) async {}
}

class _Window implements XiaohongshuDesktopWebSession {
  _Window(this.url, this.cookie, this.send);
  final String url;
  final String cookie;
  final void Function(dynamic message) send;
  bool closed = false;
  String? requestId;

  @override
  Future<void> close() async => closed = true;

  @override
  Future<void> evaluateJavaScript(String script) async {
    requestId = RegExp(r'"id":"(chat:\d+)"').firstMatch(script)!.group(1);
  }

  void reply(String id) => send({
        'ok': true,
        'id': requestId,
        'data': {
          'comments': [
            {'id': id, 'desc': 'fixture'}
          ],
          'displayViewerCount': '1.2万',
        },
      });
}

class _Factory implements XiaohongshuDesktopWebSessionFactory {
  final windows = <_Window>[];
  Object? failure;

  @override
  Future<XiaohongshuDesktopWebSession> create({
    required String initialUrl,
    required String cookie,
    required void Function(dynamic message) onMessage,
  }) async {
    if (failure case final error?) throw error;
    final window = _Window(initialUrl, cookie, onMessage);
    windows.add(window);
    return window;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const a = '12345678';
  const b = '87654321';
  late XiaohongshuSite site;
  late _Factory factory;
  late XiaohongshuWindowsChatService service;

  setUp(() {
    site = XiaohongshuSite();
    factory = _Factory();
    service = XiaohongshuWindowsChatService(site: site, factory: factory)
      ..onInit();
  });
  tearDown(() {
    service.onClose();
    expect(site.interactionBridge, isNull);
  });

  test('only viewing-page comments can open a Windows WebView', () async {
    expect(site.requestBridge, isNull);
    expect(site.discoveryRequestBridge, isNull);
    expect(site.interactionBridge, same(service));
    await expectLater(
      service.request(method: 'GET', path: XiaohongshuSite.roomInfoPath),
      throwsA(isA<CoreError>()),
    );
    await expectLater(
      service.request(method: 'POST', path: XiaohongshuSite.interactionPath),
      throwsA(isA<CoreError>()),
    );
    await expectLater(
        site.getInteractionPage('../$a', 0), throwsA(isA<CoreError>()));
    expect(factory.windows, isEmpty);
  });

  test('rooms poll independently, reuse their own window and release by id',
      () async {
    final first = site.getInteractionPage(a, 0);
    final second = site.getInteractionPage(b, 0);
    await Future<void>.delayed(Duration.zero);
    final left = factory.windows.first;
    final right = factory.windows.last;
    expect(left.url, 'https://www.xiaohongshu.com/livestream/$a');
    expect(right.url, endsWith('/$b'));
    right.reply('right');
    left.reply('left');
    expect((await first).comments.single.id, 'left');
    expect((await second).comments.single.id, 'right');
    await service.releaseRoom(a);
    expect(left.closed, isTrue);
    expect(right.closed, isFalse);
    final next = site.getInteractionPage(b, 0);
    await Future<void>.delayed(Duration.zero);
    right.reply('next');
    expect((await next).viewerCount, 12000);
    expect(factory.windows, hasLength(2));
    expect(await service.didRequestAppExit(), AppExitResponse.exit);
    expect(right.closed, isTrue);
    await expectLater(
        site.getInteractionPage(b, 0), throwsA(isA<CoreCancelledError>()));
  });

  test('login and logout discard outstanding reads and old page replies',
      () async {
    final account = XiaohongshuAccountService(site: site, storage: _Storage())
      ..onInit();
    expect(account.usesDesktopChat, isTrue);
    final old = expectLater(
        site.getInteractionPage(a, 0), throwsA(isA<CoreCancelledError>()));
    await Future<void>.delayed(Duration.zero);
    final guest = factory.windows.single;
    expect(guest.cookie, isEmpty);
    await account.setCookie('session=test');
    await old;
    expect(guest.closed, isTrue);
    final fresh = site.getInteractionPage(a, 0);
    await Future<void>.delayed(Duration.zero);
    final member = factory.windows.last;
    expect(member.cookie, 'session=test');
    guest.reply('stale');
    member.reply('fresh');
    expect((await fresh).comments.single.id, 'fresh');
    await account.clearCookie();
    expect(member.closed, isTrue);
    expect(site.cookie, isEmpty);
  });

  test('missing runtime remains actionable and plugin errors stay private',
      () async {
    factory.failure = XiaohongshuWebSessionUnavailableError.webView2Runtime();
    await expectLater(site.getInteractionPage(a, 0),
        throwsA(isA<XiaohongshuWebSessionUnavailableError>()));
    factory.failure = StateError('untrusted details');
    await expectLater(
        site.getInteractionPage(a, 0),
        throwsA(isA<CoreError>().having(
            (e) => e.message, 'safe error', isNot(contains('untrusted')))));
  });
}
