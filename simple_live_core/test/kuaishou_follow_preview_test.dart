import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

Map<String, dynamic> _room({String caption = '公开标题', String id = 'room'}) => {
      'isLiving': true,
      'caption': caption,
      'poster': 'https://example.com/public.jpg',
      'author': {'id': id, 'name': '昵称', 'avatar': 'avatar'},
      'gameInfo': {'name': '游戏'},
      'liveStream': {'id': 'stream'},
    };

String _page(Map room) {
  final state = jsonEncode({
    'liveroom': {
      'playList': [room]
    }
  });
  return '<script>window.__INITIAL_STATE__=$state;</script>';
}

void main() {
  late KuaishouSite site;
  late Map<String, dynamic> room;
  late Map<String, dynamic> extra;
  late List<RequestOptions> public;
  late List<RequestOptions> account;
  late DateTime now;

  Future<LiveRoomDetail?> preview({bool supplement = true}) =>
      KuaishouRequestTrace.run(
        KuaishouRequestSource.followStatus,
        () => site.getFollowRoomDetail(roomId: 'room', supplement: supplement),
        scopeId: 'kuaishou:follow-refresh',
      );

  void login() => site.activateAccountSession(
        sessionKey: 'main',
        cookie: 'kuaishou.live.web_st=test',
        kww: '',
      );

  setUp(() {
    now = DateTime.utc(2026);
    room = _room();
    extra = _room(caption: '补充标题')
      ..['poster'] = 'https://example.com/extra.jpg';
    public = [];
    account = [];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          public.add(options);
          if (options.path.endsWith('/live_api/home/list')) {
            handler.resolve(Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'data': {
                    'list': [
                      {
                        'gameLiveInfo': [
                          {
                            'liveInfo': [room]
                          }
                        ]
                      }
                    ]
                  }
                }));
            return;
          }
          handler.resolve(Response<String>(
              requestOptions: options, statusCode: 200, data: _page(room)));
        },
      ));
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      account.add(options);
      handler.resolve(Response<String>(
          requestOptions: options, statusCode: 200, data: _page(extra)));
    });
    HttpClient.instance.dio.interceptors.add(interceptor);
    addTearDown(() => HttpClient.instance.dio.interceptors.remove(interceptor));
    site = KuaishouSite(
      anonymousDio: dio,
      nowProvider: () => now,
      coordinator: KuaishouRequestCoordinator(
        nowProvider: () => now,
        minInterval: Duration.zero,
        maxJitter: Duration.zero,
      ),
    )..activateAnonymousMode();
  });

  test('游客无播放地址也能一次拿到状态和标题，缓存到期后可更新', () async {
    final status = await preview(supplement: false);
    expect(status?.resolvedLiveStatus, LiveStatusState.live);
    expect((await preview())?.title, '公开标题');
    expect(public, hasLength(1));
    expect(public.single.headers['cookie'], isNull);
    expect(account, isEmpty);
    now = now.add(const Duration(seconds: 61));
    room['caption'] = '换标题';
    expect((await preview())?.title, '换标题');
    expect(public, hasLength(2));
  });

  test('已登录且字段齐全时并发请求只读一次公开页', () async {
    login();
    final results =
        await Future.wait([preview(), preview(), preview(supplement: false)]);
    expect(results.map((d) => d?.title), everyElement('公开标题'));
    expect(public, hasLength(1));
    expect(account, isEmpty);
  });

  test('缺标题时只补一次，保留公开页封面且不返回凭证', () async {
    login();
    room['caption'] = '';
    expect((await preview(supplement: false))?.title, isEmpty);
    expect(account, isEmpty);
    final results = await Future.wait([preview(), preview()]);
    for (final detail in [...results, await preview()]) {
      expect(detail?.title, '补充标题');
      expect(detail?.cover, 'https://example.com/public.jpg');
      expect(detail?.danmakuData, isNull);
      expect(detail?.data, isNull);
    }
    expect(public, hasLength(1));
    expect(account, hasLength(1));
    expect(account.single.headers['cookie'],
        contains('kuaishou.live.web_st=test'));
    site.activateAnonymousMode();
    expect((await preview())?.title, isEmpty);
  });

  test('HTTP 200 限流后既不请求登录页也不重复访问公开页', () async {
    login();
    room = {
      'isLiving': false,
      'errorType': {'type': 2, 'title': '请求过快，请稍后重试'}
    };
    expect(await preview(), isNull);
    expect(site.coordinator.inCooldown, isTrue);
    expect(await preview(), isNull);
    expect(account, isEmpty);
    expect(public, hasLength(1));
  });

  test('补齐遇到限流仍保留已确认的直播状态和封面', () async {
    login();
    room['caption'] = '';
    extra = {
      'isLiving': false,
      'errorType': {'type': 2, 'title': '请求过快，请稍后重试'}
    };
    final detail = await preview();
    expect(detail?.status, isTrue);
    expect(detail?.cover, isNotEmpty);
    expect(detail?.title, isEmpty);
    expect(site.coordinator.inCooldown, isTrue);
    await preview();
    expect(public, hasLength(1));
    expect(account, hasLength(1));
  });

  test('列表无播放地址也能复用预览，过期后重新确认状态', () async {
    await site.getRecommendRooms();
    expect((await preview())?.title, '公开标题');
    expect(public, hasLength(1));
    now = now.add(const Duration(seconds: 61));
    room = {
      'isLiving': false,
      'author': {'id': 'room'}
    };
    expect((await preview())?.resolvedLiveStatus, LiveStatusState.offline);
    expect(public, hasLength(2));
  });

  test('真实标题恰好等于分类名时仍保留，不触发登录补齐', () async {
    login();
    room['caption'] = '游戏';
    expect((await preview())?.title, '游戏');
    expect(account, isEmpty);
  });

  test('进房后关注复用标题，不传递直播地址', () async {
    room['liveStream'] = {
      'id': 'stream',
      'playUrls': {
        'h264': {
          'adaptationSet': {
            'representation': [
              {'url': 'https://example.com/play.flv'}
            ]
          }
        }
      }
    };
    await KuaishouRequestTrace.run(KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'room'));
    final detail = await preview();
    expect(detail?.title, '公开标题');
    expect(detail?.data, isNull);
    expect(public, hasLength(1));
  });

  test('返回其他主播时不能串写标题或发起登录补齐', () async {
    login();
    room = _room(id: 'other');
    expect(await preview(), isNull);
    expect(await preview(), isNull);
    expect(public, hasLength(1));
    expect(account, isEmpty);
  });
}
