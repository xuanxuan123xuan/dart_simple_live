import 'dart:async';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

const _room = '123456789';

class _GuestPage
    implements XiaohongshuRequestBridge, XiaohongshuSessionLifecycle {
  final cursors = <int>[];
  int releases = 0;
  int failures = 0;

  @override
  Future<void> releaseRoom(String roomId) async {
    expect(roomId, _room);
    releases++;
  }

  @override
  Future<dynamic> request({
    required String method,
    required String path,
    Map<String, dynamic>? query,
    dynamic body,
  }) async {
    expect(path, XiaohongshuSite.interactionPath);
    expect(method, 'GET');
    expect(query!['roomId'], _room);
    expect(query['size'], 10);
    final cursor = query['startTimestamp'] as int;
    cursors.add(cursor);
    if (cursors.length <= failures) {
      throw CoreError('timeout', kind: CoreErrorKind.network);
    }
    return {
      'data': {
        'endTimestamp': cursor + 1,
        'viewerCount': cursor,
        'comments': [
          if (cursor > 0) {'id': cursor - 1, 'desc': 'previous'},
          {'id': cursor, 'desc': 'new'},
        ],
      }
    };
  }
}

void main() {
  late _GuestPage page;
  late XiaohongshuSite site;
  late XiaohongshuDanmakuArgs args;
  late LiveDanmaku receiver;
  late int direct;

  setUp(() async {
    direct = 0;
    page = _GuestPage();
    site = XiaohongshuSite(requestBridge: page);
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      expect(options.headers.containsKey('Cookie'), isFalse);
      if (options.uri.path == '/livestream/$_room') {
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: 'window.__INITIAL_STATE__={"liveStatus":"success",'
              '"roomInfo":{"roomId":"$_room","status":2}};',
        ));
        return;
      }
      expect(options.uri.path, XiaohongshuSite.interactionPath);
      direct++;
      handler.reject(DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response(requestOptions: options, statusCode: 406),
      ));
    });
    final interceptors = HttpClient.instance.dio.interceptors;
    interceptors.add(interceptor);
    addTearDown(() => interceptors.remove(interceptor));
    final detail = await site.getRoomDetail(roomId: _room);
    final source = detail.danmakuData as XiaohongshuDanmakuArgs;
    args = XiaohongshuDanmakuArgs(
      roomId: source.roomId,
      fetchPage: source.fetchPage,
      onStop: source.onStop,
      retryDelay: Duration.zero,
      pollingIntervalOverride: Duration.zero,
    );
    receiver = site.getDanmaku();
    addTearDown(receiver.stop);
  });

  test('guest WebView continues after direct 406 without an account', () async {
    final done = Completer<void>();
    final viewers = <int>[];
    final messages = <String>[];
    receiver.onMessage = (msg) {
      if (msg.type == LiveMessageType.online) viewers.add(msg.data as int);
      if (msg.type == LiveMessageType.chat) messages.add(msg.message);
      if (messages.length == 4 && !done.isCompleted) done.complete();
    };
    await receiver.start(args);
    await done.future.timeout(const Duration(seconds: 3));
    await receiver.stop();
    expect(direct, 1);
    expect(page.cursors, [0, 1, 2, 3]);
    expect(viewers, [0, 1, 2, 3]);
    expect(messages, List.filled(4, 'new'));
    expect(page.releases, 1);
  });

  test('direct and WebView attempts share one budget, manual restart works',
      () async {
    page.failures = 2;
    final errors = <String>[];
    var ready = 0;
    receiver.onReady = () => ready++;
    receiver.onClose = errors.add;
    await receiver.start(args);
    expect(direct + page.cursors.length, 3);
    expect(errors.single, contains('网络'));
    expect(ready, 0);
    expect(page.releases, 1);
    await receiver.start(args);
    await receiver.stop();
    expect(ready, 1);
    expect(direct, 1);
    expect(page.cursors, [0, 0, 0]);
    expect(page.releases, 2);
  });

  test('dedicated viewing page skips H5 and owns room cleanup', () async {
    final viewingPage = _GuestPage();
    site.interactionBridge = viewingPage;
    await receiver.start(args);
    await receiver.stop();
    expect(viewingPage.cursors, [0]);
    expect(viewingPage.releases, 1);
    expect(page.cursors, isEmpty);
    expect(page.releases, 0);
    expect(direct, 0);
    site.interactionBridge = null;
    await site.getInteractionPage(_room, 9);
    expect(direct, 1);
    expect(page.cursors, [9]);
  });

  test('one-shot interaction still falls back to the guest page', () async {
    final batch = await site.getInteractionPage(_room, 9);
    expect(batch.endTimestamp, 10);
    expect(direct, 1);
    expect(page.cursors, [9]);
  });
}
