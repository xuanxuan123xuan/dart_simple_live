import 'dart:async';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/danmaku/xiaohongshu_emoji_assets.dart';
import 'package:test/test.dart';

void main() {
  test('rejects broken envelopes and login failures but accepts quiet pages',
      () {
    for (final invalid in [
      null,
      {},
      {'data': null},
      {
        'data': {'comments': 'unexpected'}
      },
      {
        'comments': [
          {'desc': {}}
        ]
      },
      {'comments': [], 'endTimestamp': 'bad'},
      {'success': false, 'comments': []},
      {
        'code': 99,
        'data': {'comments': []}
      },
    ]) {
      expect(() => XiaohongshuInteractionPage.fromResponse(invalid),
          throwsA(isA<CoreError>()));
    }
    final quiet = XiaohongshuInteractionPage.fromResponse(
        {'comments': [], 'nextRequestInterval': 90000});
    expect(quiet.hasViewerCount, isFalse);
    expect(quiet.nextRequestInterval, const Duration(seconds: 90));
  });

  test('login and malformed pages never announce readiness or retry', () async {
    for (final code in [-101, 999]) {
      var attempts = 0;
      final errors = <String>[];
      final receiver = XiaohongshuDanmaku()
        ..onClose = errors.add
        ..onReady = () => fail('unexpected ready');
      await receiver.start(XiaohongshuDanmakuArgs(
        roomId: 'a',
        retryDelay: Duration.zero,
        fetchPage: (_) async {
          attempts++;
          return XiaohongshuInteractionPage.fromResponse(
              {'code': code, 'success': false, 'msg': 'private'});
        },
      ));
      expect(attempts, 1);
      expect(errors.single, contains(code == -101 ? '登录' : '响应异常'));
      expect(errors.single, isNot(contains('private')));
    }
  });

  test('missing desktop runtime reports the installation hint once', () async {
    final errors = <String>[];
    final receiver = XiaohongshuDanmaku()..onClose = errors.add;
    var attempts = 0;
    await receiver.start(XiaohongshuDanmakuArgs(
      roomId: 'desktop',
      fetchPage: (_) async {
        attempts++;
        throw XiaohongshuWebSessionUnavailableError.webView2Runtime();
      },
    ));
    expect(errors.single, contains('WebView2 Runtime'));
    expect(attempts, 1);
  });

  test('429 pauses manual reconnect including a newly created receiver',
      () async {
    final site = XiaohongshuSite();
    var calls = 0;
    for (var i = 0; i < 2; i++) {
      final errors = <String>[];
      final receiver = site.getDanmaku()..onClose = errors.add;
      await receiver.start(XiaohongshuDanmakuArgs(
        roomId: 'a',
        fetchPage: (_) async {
          calls++;
          throw CoreError('secret', statusCode: 429, retryAfter: '120');
        },
      ));
      expect(errors.single, matches(RegExp('1[12][0-9]秒')));
    }
    expect(calls, 1);
    final other = site.getDanmaku();
    var ready = false;
    other.onReady = () => ready = true;
    await other.start(XiaohongshuDanmakuArgs(
      roomId: 'b',
      fetchPage: (_) async => _page(),
    ));
    expect(ready, isTrue);
    await other.stop();
  });

  test(
      'cursor never rolls back, attempts reset per page, untimed repeats merge',
      () async {
    final cursors = <int>[];
    final chats = <String>[];
    final closed = Completer<String>();
    final receiver = XiaohongshuDanmaku()
      ..onClose = closed.complete
      ..onMessage = (msg) {
        if (msg.type == LiveMessageType.chat) chats.add(msg.message);
      };
    await receiver.start(XiaohongshuDanmakuArgs(
      roomId: 'a',
      retryDelay: Duration.zero,
      pollingIntervalOverride: Duration.zero,
      fetchPage: (cursor) async {
        cursors.add(cursor);
        if (![1, 4, 5].contains(cursors.length)) {
          throw CoreError('network', kind: CoreErrorKind.network);
        }
        return _page(
            endTimestamp: {1: 50, 4: 33, 5: 77}[cursors.length]!,
            comments: [_comment(message: 'repeat')]);
      },
    ));
    expect(await closed.future, contains('网络'));
    expect(cursors, [0, 50, 50, 50, 50, 77, 77, 77]);
    expect(chats, ['repeat']);
  });

  test('two views share one feed and an account change cancels in-flight pages',
      () async {
    final site = XiaohongshuSite();
    final pending = Completer<XiaohongshuInteractionPage>();
    final received = <String>[];
    final stopped = <String>[];
    final errors = <String>[];
    var requests = 0;
    LiveDanmaku subscribe(String view) => site.getDanmaku()
      ..onMessage = (msg) {
        if (msg.type == LiveMessageType.chat) received.add(view);
      }
      ..onClose = errors.add;
    final args = XiaohongshuDanmakuArgs(
      roomId: 'a',
      onStop: () async => stopped.add('a'),
      fetchPage: (_) {
        requests++;
        return pending.future;
      },
    );
    final first = subscribe('first');
    final second = subscribe('second');
    final other = subscribe('other');
    final started = first.start(args);
    await _waitUntil(() => requests == 1);
    await second.start(args);
    await first.stop();
    expect(stopped, isEmpty);
    await other.start(XiaohongshuDanmakuArgs(
      roomId: 'b',
      onStop: () async => stopped.add('b'),
      fetchPage: (_) async => _page(comments: [_comment(message: 'hello')]),
    ));
    await other.stop();
    expect(stopped, ['b']);
    site.cookie = 'new=session';
    pending.complete(_page(comments: [_comment(message: 'late')]));
    await started;
    expect(received, ['other']);
    expect(errors.single, contains('账号'));
    expect(requests, 1);
    expect(stopped, ['b', 'a']);
  });

  test('parses comments, server cursor, default interval, and display counts',
      () {
    final page = XiaohongshuInteractionPage.fromResponse({
      'data': {
        'comments': [
          {
            'id': 'comment-1',
            'profile': {
              'nickname': '昵称',
              'avatar': 'https://example.com/avatar.jpg',
            },
            'desc': '评论正文',
            'createTime': 1712345678,
          },
        ],
        'endTimestamp': 456,
        'displayViewerCount': '1万+',
        'displayPraiseCount': '1千+',
      },
    });

    expect(page.endTimestamp, 456);
    expect(page.nextRequestInterval, const Duration(seconds: 5));
    expect(page.viewerCount, 10000);
    expect(page.praiseCount, 1000);
    expect(page.hasViewerCount, isTrue);
    expect(page.comments, hasLength(1));
    expect(page.comments.single.id, 'comment-1');
    expect(page.comments.single.userName, '昵称');
    expect(page.comments.single.message, '评论正文');
    expect(page.comments.single.timestamp, '1712345678');
    expect(page.comments.single.avatar, 'https://example.com/avatar.jpg');

    final zeroViewers = XiaohongshuInteractionPage.fromResponse({
      'data': {'viewerCount': '0', 'nextRequestInterval': 0},
    });
    expect(zeroViewers.viewerCount, 0);
    expect(zeroViewers.hasViewerCount, isTrue);
    expect(zeroViewers.nextRequestInterval, const Duration(seconds: 5));
  });

  test('preserves Redmoji positions and only deduplicates the URL list',
      () async {
    const message = '😀[笑哭R][捂脸R][未知R][笑哭R]结束';
    const laugh = 'https://picasso-static.xiaohongshu.com/fe-platform/'
        'ca75b2fc85b0a3e171fe5df1cbf90efdcd3ba571.png';
    const facepalm = 'https://picasso-static.xiaohongshu.com/fe-platform/'
        '83278234fdeb5c36682334f6eb756d243ee62201.png';
    final chats = <LiveMessage>[];
    final receiver = XiaohongshuDanmaku()..onMessage = chats.add;
    await receiver.start(XiaohongshuDanmakuArgs(
      roomId: 'emoji',
      fetchPage: (_) async => XiaohongshuInteractionPage.fromResponse({
        'comments': [
          {'desc': message},
          {'desc': '[笑哭][未知R]😀'},
        ],
      }),
    ));
    await receiver.stop();

    expect(chats.first.message, message);
    expect(chats.first.imageUrls, [laugh, facepalm]);
    final spans = chats.first.spans!;
    expect(spans.map((s) => s.text ?? s.imageUrl),
        ['😀', laugh, facepalm, '[未知R]', laugh, '结束']);
    expect(spans.map((s) => s.text ?? s.fallbackText).join(), message);
    expect(chats.last.message, '[笑哭][未知R]😀');
    expect(chats.last.spans, isNull);
    expect(chats.last.imageUrls, isNull);
  });

  test('all official Xiaohongshu tokens round trip as image spans', () async {
    expect(xiaohongshuEmojiAssets.keys,
        containsAll(['[doge]', '[蹲后续H]', '[惊吓H]', '[天幕R]']));
    final chats = <LiveMessage>[];
    final receiver = XiaohongshuDanmaku()..onMessage = chats.add;
    await receiver.start(XiaohongshuDanmakuArgs(
      roomId: 'all-emoji',
      fetchPage: (_) async => XiaohongshuInteractionPage.fromResponse({
        'comments': [
          {'desc': xiaohongshuEmojiAssets.keys.join()},
        ],
      }),
    ));
    await receiver.stop();

    final spans = chats.single.spans!;
    expect(spans.map((s) => s.fallbackText), xiaohongshuEmojiAssets.keys);
    expect(spans.map((s) => s.imageUrl), xiaohongshuEmojiAssets.values);
    for (final url in xiaohongshuEmojiAssets.values) {
      final uri = Uri.parse(url);
      expect(uri.scheme, 'https');
      expect(uri.host,
          isIn(['picasso-static.xiaohongshu.com', 'fe-video-qc.xhscdn.com']));
      expect(uri.path, startsWith('/fe-platform/'));
    }
  });

  test('starts at cursor zero, advances to endTimestamp, and deduplicates',
      () async {
    final cursors = <int>[];
    final messages = <LiveMessage>[];
    final danmaku = XiaohongshuDanmaku()..onMessage = messages.add;
    await danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'room-a',
      pollingIntervalOverride: Duration.zero,
      fetchPage: (cursor) async {
        cursors.add(cursor);
        if (cursors.length == 1) {
          return _page(
            endTimestamp: 123,
            viewerCount: 9,
            comments: [
              _comment(id: 'id-1', message: '有 id 的评论', timestamp: '10'),
              _comment(message: '同文', timestamp: '10'),
            ],
          );
        }
        return _page(
          endTimestamp: 456,
          viewerCount: 0,
          comments: [
            // The stable ID wins even if a server timestamp changes.
            _comment(id: 'id-1', message: '有 id 的评论', timestamp: '11'),
            // Repeated text at the same time is a duplicate.
            _comment(message: '同文', timestamp: '10'),
            // The timestamp keeps a later identical comment distinct.
            _comment(message: '同文', timestamp: '11'),
          ],
        );
      },
    ));

    await _waitUntil(() =>
        cursors.length >= 2 &&
        messages.where((item) => item.type == LiveMessageType.chat).length ==
            3);
    await danmaku.stop();

    expect(cursors, [0, 123]);
    final chats =
        messages.where((item) => item.type == LiveMessageType.chat).toList();
    expect(chats.map((item) => item.message), ['有 id 的评论', '同文', '同文']);
    expect(chats.every((item) => item.imageUrls == null), isTrue);
    expect(
      messages.map((item) => item.type).toSet(),
      {LiveMessageType.chat, LiveMessageType.online},
    );
    expect(
      messages
          .where((item) => item.type == LiveMessageType.online)
          .map((item) => item.data),
      [9, 0],
    );
  });

  test('retries the initial request and bounds failures without leaking errors',
      () async {
    final messages = <LiveMessage>[];
    final closeMessages = <String>[];
    var attempts = 0;
    final danmaku = XiaohongshuDanmaku()
      ..onMessage = messages.add
      ..onClose = closeMessages.add;

    await danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'room-retry',
      retryDelay: Duration.zero,
      fetchPage: (_) async {
        attempts++;
        if (attempts < 3) throw Exception('secret cookie=abc');
        return _page(endTimestamp: 20);
      },
    ));
    expect(attempts, 3);
    expect(closeMessages, isEmpty);
    await danmaku.stop();

    attempts = 0;
    await danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'room-failure',
      retryDelay: Duration.zero,
      fetchPage: (_) async {
        attempts++;
        throw Exception('response body contains cookie=secret');
      },
    ));
    expect(attempts, 3);
    expect(closeMessages, ['小红书评论连接失败，请稍后重试']);
    expect(closeMessages.single, isNot(contains('secret')));
    await danmaku.stop();

    attempts = 0;
    closeMessages.clear();
    await danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'room-core-error',
      retryDelay: Duration.zero,
      fetchPage: (_) async {
        attempts++;
        throw CoreError(
          'response contains cookie=secret',
          statusCode: 503,
          kind: CoreErrorKind.http,
        );
      },
    ));
    expect(attempts, 3);
    expect(closeMessages, ['小红书评论请求失败，请稍后重试']);
    expect(closeMessages.single, isNot(contains('secret')));
    await danmaku.stop();

    attempts = 0;
    closeMessages.clear();
    await danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'room-cancelled',
      retryDelay: Duration.zero,
      fetchPage: (_) async {
        attempts++;
        throw CoreError(
          'cookie=secret',
          kind: CoreErrorKind.cancelled,
        );
      },
    ));
    expect(attempts, 1);
    expect(closeMessages, ['小红书评论请求已取消']);
    expect(closeMessages.single, isNot(contains('secret')));
    await danmaku.stop();
  });

  test('stop cancels a pending retry timer and releases its waiter', () async {
    var attempts = 0;
    var stopCount = 0;
    final danmaku = XiaohongshuDanmaku();
    final start = danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'room-cancel-retry',
      onStop: () async => stopCount++,
      retryDelay: const Duration(days: 1),
      fetchPage: (_) async {
        attempts++;
        throw Exception('temporary');
      },
    ));

    await _waitUntil(() => attempts == 1);
    await danmaku.stop();
    await start;

    expect(attempts, 1);
    expect(stopCount, 1);
  });

  test('discards a late response from a replaced room and from stop', () async {
    final oldResponse = Completer<XiaohongshuInteractionPage>();
    final messages = <LiveMessage>[];
    var oldStopCount = 0;
    var newStopCount = 0;
    final danmaku = XiaohongshuDanmaku()..onMessage = messages.add;
    final oldStart = danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'old-room',
      onStop: () async => oldStopCount++,
      fetchPage: (_) => oldResponse.future,
    ));

    await danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'new-room',
      onStop: () async => newStopCount++,
      fetchPage: (_) async => _page(
        endTimestamp: 2,
        comments: [_comment(id: 'new', message: '新房间消息')],
      ),
    ));
    oldResponse.complete(_page(
      endTimestamp: 1,
      comments: [_comment(id: 'old', message: '旧房间消息')],
    ));
    await oldStart;

    expect(oldStopCount, 1);
    expect(
        messages
            .where((item) => item.type == LiveMessageType.chat)
            .map((item) => item.message),
        ['新房间消息']);
    await danmaku.stop();
    await danmaku.stop();
    expect(newStopCount, 1);

    final stoppedResponse = Completer<XiaohongshuInteractionPage>();
    final stoppedStart = danmaku.start(XiaohongshuDanmakuArgs(
      roomId: 'stopped-room',
      fetchPage: (_) => stoppedResponse.future,
    ));
    await danmaku.stop();
    stoppedResponse.complete(_page(
      endTimestamp: 3,
      comments: [_comment(id: 'stopped', message: '停止后的消息')],
    ));
    await stoppedStart;

    expect(
        messages
            .where((item) => item.type == LiveMessageType.chat)
            .map((item) => item.message),
        ['新房间消息']);
  });
}

XiaohongshuInteractionPage _page({
  int endTimestamp = 0,
  int viewerCount = 0,
  List<XiaohongshuComment> comments = const [],
}) =>
    XiaohongshuInteractionPage(
      comments: comments,
      endTimestamp: endTimestamp,
      nextRequestInterval: const Duration(seconds: 5),
      viewerCount: viewerCount,
      praiseCount: 99,
    );

XiaohongshuComment _comment({
  String id = '',
  required String message,
  String timestamp = '',
}) =>
    XiaohongshuComment(
      id: id,
      userName: '用户',
      message: message,
      timestamp: timestamp,
      avatar: 'https://example.com/avatar.jpg',
    );

Future<void> _waitUntil(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('Condition was not reached while yielding to the event loop');
}
