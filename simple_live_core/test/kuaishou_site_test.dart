import 'dart:async';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

void main() {
  group('KuaishouSite.resolveRoomTitle', () {
    test('prefers the room caption over the author name', () {
      expect(
        KuaishouSite.resolveRoomTitle({
          'caption': '今晚冲榜',
          'author': {'name': '测试主播'},
          'gameInfo': {'name': '王者荣耀'},
        }),
        '今晚冲榜',
      );
    });

    test('falls back through stream, game, and author fields', () {
      expect(
        KuaishouSite.resolveRoomTitle({
          'liveStream': {'caption': '直播流标题'},
          'author': {'name': '测试主播'},
        }),
        '直播流标题',
      );
      expect(
        KuaishouSite.resolveRoomTitle({
          'gameInfo': {'name': '主机游戏'},
          'author': {'name': '测试主播'},
        }),
        '主机游戏',
      );
      expect(
        KuaishouSite.resolveRoomTitle({
          'author': {'name': '测试主播'},
        }),
        '测试主播',
      );
    });
  });

  group('KuaishouSite.resolveLiveStatus', () {
    test('accepts explicit live flags', () {
      expect(KuaishouSite.resolveLiveStatus({'isLiving': true}), isTrue);
      expect(KuaishouSite.resolveLiveStatus({'living': 1}), isTrue);
    });

    test('uses playable stream evidence when the flag is stale', () {
      expect(
        KuaishouSite.resolveLiveStatus({
          'isLiving': false,
          'liveStream': {
            'id': 'stream-id',
            'playUrls': {
              'h264': {
                'adaptationSet': {
                  'representation': [
                    {'url': 'https://example.com/live.flv'},
                  ],
                },
              },
            },
          },
        }),
        isTrue,
      );
    });

    test('uses playable urls even when stream id and live flag are stale', () {
      expect(
        KuaishouSite.resolveLiveState({
          'isLiving': false,
          'liveStream': {
            'id': '',
            'playUrls': {
              'h264': {
                'adaptationSet': {
                  'representation': [
                    {'url': 'https://example.com/live.flv'},
                  ],
                },
              },
            },
          },
        }),
        LiveStatusState.live,
      );
    });

    test('accepts the flat room-list stream shape used by the live API', () {
      expect(
        KuaishouSite.resolveLiveStatus({
          'id': 'stream-id',
          'living': false,
          'playUrls': [
            {
              'adaptationSet': {
                'representation': [
                  {'url': 'https://example.com/live.flv'},
                ],
              },
            },
          ],
        }),
        isTrue,
      );
    });

    test('does not mark an empty stream as live', () {
      expect(
        KuaishouSite.resolveLiveStatus({
          'isLiving': false,
          'liveStream': {'id': '', 'playUrls': const {}},
        }),
        isFalse,
      );
    });
  });

  test('parses qualities from the flat room-list playUrls payload', () async {
    final detail = LiveRoomDetail(
      roomId: 'author-id',
      title: '直播间',
      cover: '',
      userName: '主播',
      userAvatar: '',
      online: 1,
      status: true,
      url: 'stream-id',
      data: [
        {
          'type': 'dynamic',
          'adaptationSet': {
            'representation': [
              {
                'name': '高清',
                'level': 30,
                'url': 'https://example.com/sd.flv',
              },
              {
                'name': '蓝光',
                'level': 70,
                'url': 'https://example.com/hd.flv',
              },
            ],
          },
        },
      ],
    );

    final qualities = await KuaishouSite().getPlayQualites(detail: detail);

    expect(qualities.map((item) => item.quality), ['蓝光', '高清']);
    expect(qualities.first.data, ['https://example.com/hd.flv']);
  });

  test('falls back when advertised h264 group has no stream', () async {
    final detail = LiveRoomDetail(
      roomId: 'room-id',
      title: '直播间',
      cover: '',
      userName: '主播',
      userAvatar: '',
      online: 1,
      status: true,
      url: 'stream-id',
      data: {
        'h264': const [],
        'hevc': [
          {
            'name': '蓝光',
            'level': 70,
            'url': 'https://example.com/hevc.flv',
          },
        ],
      },
    );

    final qualities = await KuaishouSite().getPlayQualites(detail: detail);

    expect(qualities, hasLength(1));
    expect(qualities.first.quality, '蓝光');
    expect(qualities.first.data, ['https://example.com/hevc.flv']);
  });

  group('KuaishouSite live-state aggregation', () {
    test('stream id is live even while playback url is delayed', () {
      expect(
        KuaishouSite.resolveLiveState({
          'liveStream': {'id': 'stream-id', 'playUrls': const {}},
        }),
        LiveStatusState.live,
      );
    });

    test('distinguishes explicit offline and missing evidence', () {
      expect(
        KuaishouSite.resolveLiveState({'isLiving': false}),
        LiveStatusState.offline,
      );
      expect(
        KuaishouSite.resolveLiveState({'caption': '风控或不完整响应'}),
        LiveStatusState.unknown,
      );
    });

    test('treats an HTTP 200 room error snapshot as unknown', () {
      expect(
        KuaishouSite.resolveLiveState({
          'isLiving': false,
          'liveStream': const {},
          'author': const {},
          'errorType': const {
            'type': 2,
            'title': '请求过快，请稍后重试',
            'content': '浏览其他内容',
          },
        }),
        LiveStatusState.unknown,
      );
    });

    test('live stream evidence wins even when an error object is present', () {
      expect(
        KuaishouSite.resolveLiveState({
          'isLiving': false,
          'liveStream': {'id': 'active-stream'},
          'errorType': const {
            'type': 2,
            'title': '请求过快，请稍后重试',
          },
        }),
        LiveStatusState.live,
      );
    });

    test('scans every playList item and live evidence wins', () {
      expect(
        KuaishouSite.resolvePlayListState([
          {'isLiving': false},
          {
            'liveStream': {'id': 'second-live-stream'},
          },
        ]),
        LiveStatusState.live,
      );
    });

    test('mixed offline and unknown remains unknown', () {
      expect(
        KuaishouSite.resolvePlayListState([
          {'isLiving': false},
          {'caption': '字段缺失'},
        ]),
        LiveStatusState.unknown,
      );
    });

    test('selects the requested room before choosing a live playlist entry',
        () {
      final room = KuaishouSite.selectLiveRoomFromPlayList([
        {
          'author': {'id': 'target-room'},
          'isLiving': false,
          'liveStream': {'id': ''},
        },
        {
          'author': {'id': 'target-room'},
          'isLiving': false,
          'liveStream': {'id': 'target-stream'},
        },
        {
          'author': {'id': 'other-room'},
          'isLiving': true,
          'liveStream': {'id': 'other-stream'},
        },
      ], 'target-room');

      expect(room, isNotNull);
      expect((room!['liveStream'] as Map)['id'], 'target-stream');
    });

    test('does not let another live playlist room override target offline', () {
      final room = KuaishouSite.selectLiveRoomFromPlayList([
        {
          'author': {'id': 'target-room'},
          'isLiving': false,
          'liveStream': {'id': ''},
        },
        {
          'author': {'id': 'other-room'},
          'isLiving': true,
          'liveStream': {'id': 'other-stream'},
        },
      ], 'target-room');

      expect(room, isNotNull);
      expect((room!['author'] as Map)['id'], 'target-room');
      expect(KuaishouSite.resolveLiveState(room), LiveStatusState.offline);
    });
  });

  test('extracts nested playable urls and rejects non-stream values', () {
    expect(
      KuaishouSite.extractPlayableUrls({
        'url': {
          'primary': 'https://example.com/live.flv',
          'backup': [
            'rtmp://example.com/live',
            'https://example.com/live.flv',
            'ftp://example.com/not-supported',
          ],
        },
        'label': '高清',
      }),
      [
        'https://example.com/live.flv',
        'rtmp://example.com/live',
      ],
    );
  });

  test('does not stringify a nested url object as a playback address',
      () async {
    final detail = LiveRoomDetail(
      roomId: 'room-id',
      title: '直播间',
      cover: '',
      userName: '主播',
      userAvatar: '',
      online: 1,
      status: true,
      url: 'https://live.kuaishou.com/u/room-id',
      data: {
        'h264': [
          {
            'name': '蓝光',
            'level': 70,
            'url': {
              'primary': 'https://example.com/live.flv',
            },
          },
        ],
      },
    );

    final qualities = await KuaishouSite().getPlayQualites(detail: detail);
    expect(qualities, hasLength(1));
    expect(qualities.single.data, ['https://example.com/live.flv']);
  });

  group('KuaishouSite.isImageUrl', () {
    test('无扩展名的 http(s) URL 视为图片（快手实时截图）', () {
      expect(
        KuaishouSite.isImageUrl(
          'https://live3.static.yximgs.com/live/game/screenshot/9tFQiiOLSg8~1785822457911~1',
        ),
        isTrue,
      );
    });

    test('常规图片扩展名视为图片', () {
      expect(KuaishouSite.isImageUrl('https://x.com/a.png'), isTrue);
      expect(KuaishouSite.isImageUrl('https://x.com/a.jpg'), isTrue);
      expect(KuaishouSite.isImageUrl('https://x.com/a.jpg?v=1'), isTrue);
    });

    test('非图片扩展名与空串不是图片', () {
      expect(KuaishouSite.isImageUrl('https://x.com/a.html'), isFalse);
      expect(KuaishouSite.isImageUrl('https://x.com/a.js'), isFalse);
      expect(KuaishouSite.isImageUrl(''), isFalse);
    });
  });

  group('KuaishouSite Cookie 会话重置', () {
    test('portable credential strips every device-scoped cookie', () {
      final sanitized = sanitizeKuaishouCredentialCookie(
        'did=a; didv=b; clientid=c; client_key=d; kpn=e; '
        'kuaishou.live.bfb1s=f; kuaishou.live.web_st=token; '
        'userId=user; kwfv1=keep; extra=value',
      );

      expect(
          sanitized,
          'kuaishou.live.web_st=token; userId=user; '
          'kwfv1=keep; extra=value');
    });

    test('resetCookieSession 清空共享 Cookie 字段与 DID 去重状态', () {
      final site = KuaishouSite();
      site.customCookie = 'kuaishou.live.web_st=abc; did=d1';
      site.cookie = 'did=d1; server_session=x';
      site.cookieObj = {'did': 'd1', 'server_session': 'x'};

      site.resetCookieSession();

      expect(site.cookie, '');
      expect(site.cookieObj, isEmpty);
      // 长期会话应重建（当前为 null，下次 _getCookie 懒初始化）。
      // 注：_sessionDio 是私有字段，通过再次 reset 幂等性间接验证。
      site.resetCookieSession();
      expect(site.cookie, '');
    });

    test('device rebuild replaces Dio and CookieJar without losing login',
        () async {
      final requestCookies = <String>[];
      Dio createAuthenticatedDio() {
        return Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                requestCookies.add(options.headers['cookie']?.toString() ?? '');
                handler.resolve(
                  Response<String>(
                    requestOptions: options,
                    statusCode: 200,
                    data: _kuaishouLivePage(
                      roomId: options.uri.pathSegments.last,
                      includePlayback: false,
                    ),
                  ),
                );
              },
            ),
          );
      }

      final site = KuaishouSite(
        authenticatedDioFactory: createAuthenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie:
              'did=old-device; clientid=old-client; kuaishou.live.web_st=login',
          kww: '',
        );

      await KuaishouRequestTrace.run(
        KuaishouRequestSource.followStatus,
        () => site.getRoomDetail(roomId: 'before-rebuild'),
      );
      final firstDio = site.authenticatedDioIdentityFor('primary');
      final firstJar = site.cookieJarIdentityFor('primary');
      expect(firstDio, isNotNull);
      expect(firstJar, isNotNull);

      expect(site.resetAccountDeviceSession('primary'), isTrue);
      expect(site.authenticatedDioIdentityFor('primary'), isNull);
      expect(site.cookieJarIdentityFor('primary'), isNull);
      expect(site.resetAccountDeviceSession('missing'), isFalse);

      await KuaishouRequestTrace.run(
        KuaishouRequestSource.followStatus,
        () => site.getRoomDetail(roomId: 'after-rebuild'),
      );
      expect(site.authenticatedDioIdentityFor('primary'), isNot(firstDio));
      expect(site.cookieJarIdentityFor('primary'), isNot(firstJar));
      expect(requestCookies, hasLength(2));
      for (final cookie in requestCookies) {
        expect(cookie, contains('kuaishou.live.web_st=login'));
        expect(cookie, isNot(contains('did=')));
        expect(cookie, isNot(contains('clientid=')));
      }
    });
  });

  group('KuaishouSite room detail cache policy', () {
    test('playback recovery bypasses detail cache like status polling', () {
      expect(
        KuaishouSite.roomDetailCacheTtlForSource(
          KuaishouRequestSource.playbackRecovery,
        ),
        isNull,
      );
      expect(
        KuaishouSite.roomDetailCacheTtlForSource(
          KuaishouRequestSource.roomStatusPolling,
        ),
        isNull,
      );
      expect(
        KuaishouSite.roomDetailCacheTtlForSource(
          KuaishouRequestSource.userEnter,
        ),
        const Duration(seconds: 15),
      );
    });
  });

  group('KuaishouSite follow status', () {
    test('reads public status without sending account credentials', () async {
      final anonymousHeaders = <Map<String, dynamic>>[];
      final authenticatedHeaders = <Map<String, dynamic>>[];
      final anonymousDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              anonymousHeaders.add(Map<String, dynamic>.from(options.headers));
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouOfflinePage(roomId: 'room-1'),
                ),
              );
            },
          ),
        );
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              authenticatedHeaders.add(Map<String, dynamic>.from(
                options.headers,
              ));
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouLivePage(
                    roomId: 'room-1',
                    includePlayback: false,
                  ),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(
        anonymousDio: anonymousDio,
        authenticatedDioFactory: () => authenticatedDio,
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=secret',
          kww: '',
        );

      final state = await site.getFollowLiveStatusState(roomId: 'room-1');

      expect(state, LiveStatusState.offline);
      expect(anonymousHeaders.single['cookie'], isNull);
      expect(authenticatedHeaders, isEmpty);
    });

    test('account detail parse failure leaves public status available',
        () async {
      var anonymousRequests = 0;
      var authenticatedRequests = 0;
      var authenticatedPageRequests = 0;
      final anonymousDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              anonymousRequests++;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouOfflinePage(roomId: 'fallback-room'),
                ),
              );
            },
          ),
        );
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              authenticatedRequests++;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<html><body>empty shell</body></html>',
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(
        anonymousDio: anonymousDio,
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=secret',
          kww: '',
        );
      final authenticatedPageInterceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path != '/u/fallback-room') {
            handler.next(options);
            return;
          }
          authenticatedPageRequests++;
          handler.resolve(
            Response<String>(
              requestOptions: options,
              statusCode: 200,
              data: '<html><body>empty shell</body></html>',
            ),
          );
        },
      );
      HttpClient.instance.dio.interceptors.add(authenticatedPageInterceptor);
      try {
        await expectLater(
          KuaishouRequestTrace.run(
            KuaishouRequestSource.followStatus,
            () => site.getRoomDetail(roomId: 'fallback-room'),
          ),
          throwsA(isA<CoreError>().having(
            (e) => e.kind,
            'kind',
            CoreErrorKind.response,
          )),
        );
        final state =
            await site.getFollowLiveStatusState(roomId: 'fallback-room');

        expect(state, LiveStatusState.offline);
        expect(authenticatedRequests, 1);
        expect(authenticatedPageRequests, 1);
        expect(anonymousRequests, 1);
      } finally {
        HttpClient.instance.dio.interceptors
            .remove(authenticatedPageInterceptor);
      }
    });

    test('follow status returns unknown when anonymous parsing fails',
        () async {
      var requests = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests++;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouRateLimitedPage(roomId: 'limited-room'),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(anonymousDio: dio);

      final state = await site.getFollowLiveStatusState(roomId: 'limited-room');

      expect(requests, 1);
      expect(state, LiveStatusState.unknown);
    });

    test('follow status forceNetwork bypasses anonymous logical cache',
        () async {
      var requests = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests++;
              final roomId = options.uri.pathSegments.last;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouOfflinePage(roomId: roomId),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(anonymousDio: dio);

      final first = await KuaishouRequestTrace.run(
        KuaishouRequestSource.followStatus,
        () => site.getFollowLiveStatusState(roomId: 'cache-room'),
        scopeId: 'kuaishou:follow-refresh',
        forceNetwork: true,
      );
      final second = await KuaishouRequestTrace.run(
        KuaishouRequestSource.followStatus,
        () => site.getFollowLiveStatusState(roomId: 'cache-room'),
        scopeId: 'kuaishou:follow-refresh',
        forceNetwork: true,
      );

      expect(first, LiveStatusState.offline);
      expect(second, LiveStatusState.offline);
      expect(requests, 2);
    });

    test('follow status propagates challenge pages instead of swallowing them',
        () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<html><body>安全验证 captcha</body></html>',
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(anonymousDio: dio);

      await expectLater(
        () => KuaishouRequestTrace.run(
          KuaishouRequestSource.followStatus,
          () => site.getFollowLiveStatusState(roomId: 'challenge-room'),
          scopeId: 'kuaishou:follow-refresh',
          forceNetwork: true,
        ),
        throwsA(
          isA<CoreError>()
              .having((error) => error.statusCode, 'statusCode', 403)
              .having(
                (error) => error.message,
                'message',
                contains('安全验证'),
              ),
        ),
      );
    });

    test('follow status physical requests can run concurrently', () async {
      var requests = 0;
      final anonymousDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) async {
              requests++;
              final roomId = options.uri.pathSegments.last;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouOfflinePage(roomId: roomId),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(anonymousDio: anonymousDio);

      final states = await Future.wait([
        site.getFollowLiveStatusState(roomId: 'room-a'),
        site.getFollowLiveStatusState(roomId: 'room-b'),
      ]);

      expect(states, everyElement(LiveStatusState.offline));
      expect(requests, 2);
    });

    test('follow status accepts live response without playback urls', () async {
      var requests = 0;
      final anonymousDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests++;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouLivePage(
                    roomId: 'status-only-live',
                    includePlayback: false,
                  ),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(anonymousDio: anonymousDio);

      final state =
          await site.getFollowLiveStatusState(roomId: 'status-only-live');

      expect(state, LiveStatusState.live);
      expect(requests, 1);
    });
  });

  group('KuaishouSite account transport isolation', () {
    test('keeps Dio, CookieJar, credentials, and detail cache per slot',
        () async {
      final createdDios = <Dio>[];
      final seenCookies = <String>[];
      Dio createAuthenticatedDio() {
        final dio = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                seenCookies.add(options.headers['cookie']?.toString() ?? '');
                handler.resolve(
                  Response<String>(
                    requestOptions: options,
                    statusCode: 200,
                    data: _kuaishouLivePage(roomId: 'room-isolated'),
                  ),
                );
              },
            ),
          );
        createdDios.add(dio);
        return dio;
      }

      final site = KuaishouSite(
        authenticatedDioFactory: createAuthenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      );

      site.activateAccountSession(
        sessionKey: 'primary',
        cookie: 'kuaishou.live.web_st=primary-token',
        kww: 'primary-kww',
      );
      final primaryDetail = await site.getRoomDetail(roomId: 'room-isolated');
      final primaryDio = site.authenticatedDioIdentityFor('primary');
      final primaryJar = site.cookieJarIdentityFor('primary');

      site.activateAccountSession(
        sessionKey: 'secondary',
        cookie: 'kuaishou.live.web_st=secondary-token',
        kww: 'secondary-kww',
      );
      final secondaryDetail = await site.getRoomDetail(roomId: 'room-isolated');
      final secondaryDio = site.authenticatedDioIdentityFor('secondary');
      final secondaryJar = site.cookieJarIdentityFor('secondary');

      site.activateAccountSession(
        sessionKey: 'primary',
        cookie: 'kuaishou.live.web_st=primary-token',
        kww: 'primary-kww',
      );
      final cachedPrimary = await site.getRoomDetail(roomId: 'room-isolated');

      expect(primaryDetail.roomId, 'room-isolated');
      expect(secondaryDetail.roomId, 'room-isolated');
      expect(cachedPrimary.roomId, 'room-isolated');
      expect(createdDios, hasLength(2));
      expect(primaryDio, isNot(same(secondaryDio)));
      expect(primaryJar, isNot(same(secondaryJar)));
      expect(site.authenticatedDioIdentityFor('primary'), same(primaryDio));
      expect(seenCookies, [
        contains('primary-token'),
        contains('secondary-token'),
      ]);
    });

    for (final scenario in [
      (
        name: 'cookie invalidation',
        statusCode: 200,
        body: '<html>登录状态已失效，请重新登录</html>',
        event: KuaishouAccountHealthEvent.credentialInvalid,
      ),
    ]) {
      test('retries one user operation on secondary after ${scenario.name}',
          () async {
        var transportIndex = 0;
        final requestCounts = <int, int>{};
        Dio createAuthenticatedDio() {
          final index = transportIndex++;
          return Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (options, handler) {
                  requestCounts[index] = (requestCounts[index] ?? 0) + 1;
                  handler.resolve(
                    Response<String>(
                      requestOptions: options,
                      statusCode: index == 0 ? scenario.statusCode : 200,
                      data: index == 0
                          ? scenario.body
                          : _kuaishouLivePage(roomId: 'fallback-room'),
                    ),
                  );
                },
              ),
            );
        }

        late final KuaishouSite site;
        final events = <KuaishouAccountHealthEvent>[];
        site = KuaishouSite(
          anonymousDio: _noPublicStream(),
          authenticatedDioFactory: createAuthenticatedDio,
          coordinator: KuaishouRequestCoordinator(
            minInterval: Duration.zero,
            maxJitter: Duration.zero,
          ),
        )
          ..activateAccountSession(
            sessionKey: 'primary',
            cookie: 'kuaishou.live.web_st=primary',
            kww: '',
          )
          ..onAccountHealthEvent = (event) {
            events.add(event);
            site.activateAccountSession(
              sessionKey: 'secondary',
              cookie: 'kuaishou.live.web_st=secondary',
              kww: '',
            );
          };

        final detail = await KuaishouRequestTrace.run(
          KuaishouRequestSource.userEnter,
          () => site.getRoomDetail(roomId: 'fallback-room'),
        );

        expect(detail.roomId, 'fallback-room');
        expect(events, [scenario.event]);
        expect(site.activeAccountSessionKey, 'secondary');
        expect(requestCounts, {0: 1, 1: 1});
      });
    }
  });

  group('KuaishouSite authenticated room warm-up', () {
    late Interceptor roomPageInterceptor;

    tearDown(() {
      HttpClient.instance.dio.interceptors.remove(roomPageInterceptor);
    });

    test('retries a live handshake page without playback using account Cookie',
        () async {
      var handshakeRequests = 0;
      var authenticatedPageRequests = 0;
      String? fallbackCookie;
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handshakeRequests += 1;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouLivePage(
                    roomId: 'warm-room',
                    includePlayback: false,
                  ),
                ),
              );
            },
          ),
        );
      roomPageInterceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path != '/u/warm-room') {
            handler.next(options);
            return;
          }
          authenticatedPageRequests += 1;
          fallbackCookie = options.headers['cookie']?.toString();
          handler.resolve(
            Response<String>(
              requestOptions: options,
              statusCode: 200,
              data: _kuaishouLivePage(
                roomId: 'warm-room',
                includePlayback: authenticatedPageRequests > 1,
              ),
            ),
          );
        },
      );
      HttpClient.instance.dio.interceptors.add(roomPageInterceptor);
      final site = KuaishouSite(
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );

      final detail = await site.getRoomDetail(roomId: 'warm-room');

      expect(KuaishouSite.extractPlayableUrls(detail.data), isNotEmpty);
      expect(handshakeRequests, 1);
      expect(authenticatedPageRequests, 2);
      expect(fallbackCookie, contains('primary-token'));
    });

    test('does not cache a live detail that still has no playback', () async {
      var handshakeRequests = 0;
      var authenticatedPageRequests = 0;
      final incompletePage = _kuaishouLivePage(
        roomId: 'incomplete-room',
        includePlayback: false,
      );
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handshakeRequests += 1;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: incompletePage,
                ),
              );
            },
          ),
        );
      roomPageInterceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path != '/u/incomplete-room') {
            handler.next(options);
            return;
          }
          authenticatedPageRequests += 1;
          handler.resolve(
            Response<String>(
              requestOptions: options,
              statusCode: 200,
              data: incompletePage,
            ),
          );
        },
      );
      HttpClient.instance.dio.interceptors.add(roomPageInterceptor);
      final site = KuaishouSite(
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );

      await expectLater(
        site.getRoomDetail(roomId: 'incomplete-room'),
        throwsA(isA<CoreError>()),
      );
      await expectLater(
        site.getRoomDetail(roomId: 'incomplete-room'),
        throwsA(isA<CoreError>()),
      );

      expect(handshakeRequests, 2);
      expect(authenticatedPageRequests, 4);
    });
  });

  group('KuaishouSite HTTP 200 rate limiting', () {
    test('only the requested room can trigger verification or cooldown',
        () async {
      final html = _kuaishouLivePage(roomId: 'playing').replaceFirst(
        '"playList":[',
        '"playList":[{"errorType":{"type":400010,"url":"/u/limited"}},'
        '{"author":{"id":"challenge"},"errorType":{"type":400002}},',
      );
      expect(KuaishouSite.looksLikeChallengePage(html, roomId: 'playing'),
          isFalse);
      expect(KuaishouSite.looksLikeChallengePage(html, roomId: 'challenge'),
          isTrue);
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          handler.resolve(Response<String>(
            requestOptions: options,
            statusCode: 200,
            data: html,
          ));
        }));
      final site = KuaishouSite(anonymousDio: dio)..activateAnonymousMode();
      expect((await site.getRoomDetail(roomId: 'playing')).status, isTrue);
      expect(site.coordinator.inCooldown, isFalse);
      await expectLater(site.getRoomDetail(roomId: 'limited'),
          throwsA(isA<KuaishouRateLimitError>()));
      expect(site.coordinator.inCooldown, isTrue);
    });

    test('public throttle stops queued entries and recovers after cooldown',
        () async {
      var now = DateTime.utc(2026, 12, 15);
      final requests = <String>[];
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          final room = options.uri.pathSegments.last;
          requests.add(room);
          handler.resolve(Response<String>(
            requestOptions: options,
            statusCode: 200,
            data: room == 'limited'
                ? _kuaishouRateLimitedPage(roomId: room)
                : _kuaishouLivePage(roomId: room),
          ));
        }));
      final site = KuaishouSite(
        anonymousDio: dio,
        coordinator: KuaishouRequestCoordinator(
          nowProvider: () => now,
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
        nowProvider: () => now,
      )..activateAnonymousMode();
      Future<LiveRoomDetail> enter(String room) => KuaishouRequestTrace.run(
            KuaishouRequestSource.userEnter,
            () => site.getRoomDetail(roomId: room),
          );
      final until = now.add(const Duration(minutes: 5));
      final limited = throwsA(isA<KuaishouRateLimitError>()
          .having((e) => e.statusCode, 'status', 429)
          .having((e) => e.cooldownUntil, 'until', until)
          .having((e) => e.rateLimitedSessionKeys, 'accounts', isEmpty));

      await enter('playing');
      await Future.wait([
        expectLater(enter('limited'), limited),
        expectLater(enter('queued'), limited),
      ]);
      now = now.add(const Duration(seconds: 20));
      await expectLater(enter('limited'), limited);
      expect(await site.getFollowLiveStatusState(roomId: 'follow'),
          LiveStatusState.unknown);
      final cached = await enter('playing');
      expect(await site.getPlayQualites(detail: cached), isNotEmpty);
      expect(requests, ['playing', 'limited']);

      now = until;
      expect((await enter('recovered')).status, isTrue);
      expect(await site.getFollowLiveStatusState(roomId: 'next'),
          LiveStatusState.live);
      expect(requests, ['playing', 'limited', 'recovered', 'next']);
    });

    test('public HTTP 429 does not start an account request', () async {
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          handler.reject(DioException.badResponse(
            statusCode: 429,
            requestOptions: options,
            response:
                Response<String>(requestOptions: options, statusCode: 429),
          ));
        }));
      final site = KuaishouSite(anonymousDio: dio)
        ..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=test',
          kww: '',
        );
      await expectLater(
        KuaishouRequestTrace.run(KuaishouRequestSource.userEnter,
            () => site.getRoomDetail(roomId: 'blocked')),
        throwsA(isA<KuaishouRateLimitError>()),
      );
      expect(site.authenticatedDioIdentityFor('primary'), isNull);
      expect(site.coordinator.inCooldown, isTrue);
    });

    test('room text and stream IDs cannot trigger a false limit', () async {
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          handler.resolve(Response<String>(
            requestOptions: options,
            statusCode: 200,
            data:
                _kuaishouLivePage(roomId: '400010').replaceFirst('主播', '请求过快'),
          ));
        }));
      final site = KuaishouSite(anonymousDio: dio)..activateAnonymousMode();
      expect((await site.getRoomDetail(roomId: '400010')).status, isTrue);
      expect(site.coordinator.inCooldown, isFalse);
    });

    test('tries the backup account without starting host-wide cooldown',
        () async {
      var handshakeRequests = 0;
      var fallbackRequests = 0;
      final accountEvents = <KuaishouAccountHealthEvent>[];
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handshakeRequests += 1;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: handshakeRequests == 1
                      ? _kuaishouRateLimitedPage(roomId: 'limited-room')
                      : _kuaishouLivePage(roomId: 'limited-room'),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(
        anonymousDio: _noPublicStream(),
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );
      site.accountFallbackProvider = (_) {
        fallbackRequests += 1;
        return const KuaishouAccountFallbackSession(
          sessionKey: 'secondary',
          cookie: 'kuaishou.live.web_st=secondary-token',
          kww: '',
        );
      };
      site.accountFallbackAvailabilityProvider = (_) => true;
      site.onAccountSessionHealthEvent = (_, event) {
        accountEvents.add(event);
      };

      final recovered = await KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'limited-room'),
      );

      expect(recovered.resolvedLiveStatus, LiveStatusState.live);
      expect(site.coordinator.inCooldown, isFalse);
      expect(site.activeAccountSessionKey, 'primary');
      expect(handshakeRequests, 2);
      expect(fallbackRequests, 1);
      expect(accountEvents, [KuaishouAccountHealthEvent.rateLimited]);
    });

    test('starts cooldown when no fallback account is actually available',
        () async {
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouRateLimitedPage(roomId: 'limited-room'),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(
        anonymousDio: _noPublicStream(),
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );
      site.accountFallbackProvider = (_) => null;
      site.accountFallbackAvailabilityProvider = (_) => false;

      Object? caught;
      try {
        await KuaishouRequestTrace.run(
          KuaishouRequestSource.userEnter,
          () => site.getRoomDetail(roomId: 'limited-room'),
        );
      } catch (error) {
        caught = error;
      }

      expect(caught, isA<KuaishouRateLimitError>());
      final rateLimit = caught! as KuaishouRateLimitError;
      expect(rateLimit.attemptedSessionKeys, ['primary']);
      expect(rateLimit.rateLimitedSessionKeys, ['primary']);
      expect(rateLimit.cooldownUntil, isNotNull);
      expect(site.coordinator.inCooldown, isTrue);
    });

    test('keeps primary 429 when the fallback account later fails to parse',
        () async {
      // 握手返回空壳后还会走共享客户端重读房间页，固定两次响应。
      var pageRequests = 0;
      final page = InterceptorsWrapper(onRequest: (options, handler) {
        pageRequests++;
        handler.resolve(Response<String>(
          requestOptions: options,
          statusCode: 200,
          data: '<html><body>empty shell</body></html>',
        ));
      });
      HttpClient.instance.dio.interceptors.add(page);
      addTearDown(() => HttpClient.instance.dio.interceptors.remove(page));
      var transportIndex = 0;
      Dio createAuthenticatedDio() {
        final index = transportIndex++;
        return Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                handler.resolve(
                  Response<String>(
                    requestOptions: options,
                    statusCode: 200,
                    data: index == 0
                        ? _kuaishouRateLimitedPage(roomId: 'limited-room')
                        : '<html><body>empty shell</body></html>',
                  ),
                );
              },
            ),
          );
      }

      final site = KuaishouSite(
        anonymousDio: _noPublicStream(),
        authenticatedDioFactory: createAuthenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );
      site.accountFallbackProvider =
          (_) => const KuaishouAccountFallbackSession(
                sessionKey: 'secondary',
                cookie: 'kuaishou.live.web_st=secondary-token',
                kww: '',
              );
      site.accountFallbackAvailabilityProvider = (_) => true;

      Object? caught;
      try {
        await KuaishouRequestTrace.run(
          KuaishouRequestSource.userEnter,
          () => site.getRoomDetail(roomId: 'limited-room'),
        );
      } catch (error) {
        caught = error;
      }

      expect(caught, isA<KuaishouRateLimitError>());
      final rateLimit = caught! as KuaishouRateLimitError;
      expect(rateLimit.statusCode, 429);
      expect(rateLimit.attemptedSessionKeys, ['primary', 'secondary']);
      expect(rateLimit.rateLimitedSessionKeys, ['primary']);
      expect(pageRequests, 1);
      expect(site.coordinator.inCooldown, isTrue);
    });

    test('follow refresh 429 arms global cooldown and pauses later refreshes',
        () async {
      var requests = 0;
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests += 1;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouRateLimitedPage(roomId: 'limited-room'),
                ),
              );
            },
          ),
        );
      final accountEvents = <KuaishouAccountHealthEvent>[];
      final site = KuaishouSite(
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )
        ..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        )
        ..onAccountSessionHealthEvent = (_, event) {
          accountEvents.add(event);
        };

      await expectLater(
        KuaishouRequestTrace.run(
          KuaishouRequestSource.followStatus,
          () => site.getRoomDetail(roomId: 'limited-room'),
          scopeId: 'kuaishou:follow-refresh',
          forceNetwork: true,
        ),
        throwsA(
          isA<CoreError>().having((error) => error.statusCode, 'status', 429),
        ),
      );

      // Follow refresh has no in-core account failover, so the throttle is
      // terminal for this attempt and must pause host-wide background traffic.
      expect(site.coordinator.inCooldown, isTrue);
      // A transient device/IP limit is reported for a short account cooldown,
      // but it is not treated as invalid credentials or a day suspension.
      expect(accountEvents, [KuaishouAccountHealthEvent.rateLimited]);

      // A later refresh is served entirely from the cooldown gate: the state is
      // reported as unknown (not a false "offline") and no request is issued.
      final requestsAfterCooldown = requests;
      final nextState = await KuaishouRequestTrace.run(
        KuaishouRequestSource.followStatus,
        () => site.getFollowLiveStatusState(roomId: 'another-room'),
        scopeId: 'kuaishou:follow-refresh',
        forceNetwork: true,
      );

      expect(nextState, LiveStatusState.unknown);
      expect(requests, requestsAfterCooldown,
          reason: 'cooldown must stop further follow-refresh network requests');
    });

    test(
        'follow refresh room requests observe the coordinator minimum interval',
        () async {
      final requestTimes = <DateTime>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requestTimes.add(DateTime.now());
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouOfflinePage(
                    roomId: options.uri.pathSegments.last,
                  ),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(
        anonymousDio: dio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: const Duration(milliseconds: 120),
          maxJitter: Duration.zero,
        ),
      );

      await Future.wait([
        for (final roomId in const ['pace-a', 'pace-b', 'pace-c'])
          KuaishouRequestTrace.run(
            KuaishouRequestSource.followStatus,
            () => site.getFollowLiveStatusState(roomId: roomId),
            scopeId: 'kuaishou:follow-refresh',
            forceNetwork: true,
          ),
      ]);

      expect(requestTimes, hasLength(3));
      // Previously follow refresh bypassed the coordinator lane, so concurrent
      // room requests went out back-to-back with no spacing at all.
      for (var i = 1; i < requestTimes.length; i++) {
        final gap = requestTimes[i].difference(requestTimes[i - 1]);
        expect(
          gap,
          greaterThanOrEqualTo(const Duration(milliseconds: 100)),
          reason: 'request $i should be spaced by the coordinator interval',
        );
      }
    });
  });

  group('KuaishouSite foreground account fallback', () {
    test('uses the secondary account after the primary request fails',
        () async {
      var transportIndex = 0;
      final authenticatedRequests = <int, int>{};
      Dio createAuthenticatedDio() {
        final index = transportIndex++;
        return Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                authenticatedRequests[index] =
                    (authenticatedRequests[index] ?? 0) + 1;
                handler.resolve(
                  Response<String>(
                    requestOptions: options,
                    statusCode: 200,
                    data: index == 0
                        ? _kuaishouRateLimitedPage(roomId: 'fallback-live-room')
                        : _kuaishouLivePage(
                            roomId: 'fallback-live-room',
                            includeDanmakuCredentials: true,
                          ),
                  ),
                );
              },
            ),
          );
      }

      final site = KuaishouSite(
        anonymousDio: _noPublicStream(),
        authenticatedDioFactory: createAuthenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );
      site.accountFallbackProvider =
          (_) => const KuaishouAccountFallbackSession(
                sessionKey: 'secondary',
                cookie: 'kuaishou.live.web_st=secondary-token',
                kww: '',
              );
      site.accountFallbackAvailabilityProvider = (_) => true;

      final detail = await KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'fallback-live-room'),
      );
      final danmaku = detail.danmakuData as KuaishouDanmakuArgs;

      expect(detail.resolvedLiveStatus, LiveStatusState.live);
      expect(danmaku.hasConnectionInfo, isTrue);
      expect(authenticatedRequests, {0: 1, 1: 1});
    });

    test('does not use anonymous playback after both accounts fail', () async {
      var transportIndex = 0;
      final authenticatedRequests = <int, int>{};
      Dio createAuthenticatedDio() {
        final index = transportIndex++;
        return Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                authenticatedRequests[index] =
                    (authenticatedRequests[index] ?? 0) + 1;
                handler.resolve(
                  Response<String>(
                    requestOptions: options,
                    statusCode: 200,
                    data: _kuaishouRateLimitedPage(
                      roomId: 'anonymous-fallback-room',
                    ),
                  ),
                );
              },
            ),
          );
      }

      final site = KuaishouSite(
        anonymousDio: _noPublicStream(),
        authenticatedDioFactory: createAuthenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );
      site.accountFallbackProvider =
          (_) => const KuaishouAccountFallbackSession(
                sessionKey: 'secondary',
                cookie: 'kuaishou.live.web_st=secondary-token',
                kww: '',
              );
      site.accountFallbackAvailabilityProvider = (_) => true;

      await expectLater(
        KuaishouRequestTrace.run(
          KuaishouRequestSource.userEnter,
          () => site.getRoomDetail(roomId: 'anonymous-fallback-room'),
        ),
        throwsA(isA<CoreError>()),
      );

      expect(authenticatedRequests, {0: 1, 1: 1});
    });
  });

  test('room detail reports unavailable anonymous playback without a Cookie',
      () async {
    var authenticatedSessions = 0;
    final anonymousDio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data:
                    '<script>window.__INITIAL_STATE__={"liveroom":{"playList":[{"author":{"id":"anonymous-room"},"liveStream":{"id":"","playUrls":{}}}]}};</script>',
              ),
            );
          },
        ),
      );
    final site = KuaishouSite(
      anonymousDio: anonymousDio,
      authenticatedDioFactory: () {
        authenticatedSessions += 1;
        return Dio();
      },
      coordinator: KuaishouRequestCoordinator(
        minInterval: Duration.zero,
        maxJitter: Duration.zero,
      ),
    );

    site.activateAnonymousMode();
    await expectLater(
      KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'anonymous-room'),
      ),
      throwsA(
        isA<CoreError>().having(
          (error) => error.message,
          'message',
          contains('游客播放地址'),
        ),
      ),
    );

    expect(site.getDanmaku(), isNot(isA<KuaishouDanmaku>()));
    expect(authenticatedSessions, 0);
  });

  group('KuaishouSite 弹幕冷却注入', () {
    test('冷却结束后弹幕凭证可独占探针，失败后释放', () async {
      var now = DateTime(2026);
      final coordinator = KuaishouRequestCoordinator(nowProvider: () => now);
      final site = KuaishouSite(coordinator: coordinator);
      final danmaku = site.getDanmaku();
      expect(danmaku, isA<KuaishouDanmaku>());

      // 注入的 credentialCooldownCheck 应联动站点协调器冷却状态。
      final check = (danmaku as KuaishouDanmaku).credentialCooldownCheck;
      expect(check, isNotNull);
      expect(check!(), isFalse, reason: '未冷却时不应暂停凭证重试');

      site.coordinator.beginCooldown(const Duration(minutes: 5));
      expect(check(), isTrue, reason: '协调器冷却时凭证重试应感知并暂停');
      now = now.add(const Duration(minutes: 5));
      expect(coordinator.inCooldown, isFalse);
      expect(check(), isFalse);
      final probe = Completer<bool>();
      final pending = coordinator.schedule(
        priority: KuaishouRequestPriority.danmakuCredential,
        key: 'credential-probe',
        task: () => probe.future,
      );
      expect(check(), isTrue, reason: '探针执行中禁止重复重试');
      final failure = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      probe.completeError(StateError('probe failed'));
      await failure;
      expect(check(), isFalse, reason: '失败归还探针名额');
      await coordinator.schedule(
        priority: KuaishouRequestPriority.danmakuCredential,
        key: 'probe',
        task: () async => true,
      );
      expect(check(), isFalse);
    });
  });

  group('KuaishouSite challenge page detection', () {
    test('detects the HTTP 200 request-too-fast payload', () {
      expect(
        KuaishouSite.looksLikeExplicitRateLimitText(
          _kuaishouRateLimitedPage(roomId: 'limited-room'),
        ),
        isTrue,
      );
    });

    test('detects verification pages without initial state', () {
      expect(
        KuaishouSite.looksLikeChallengePage('<html>请完成人机验证</html>'),
        isTrue,
      );
      expect(
        KuaishouSite.looksLikeChallengePage('<div id="captcha"></div>'),
        isTrue,
      );
      expect(
        KuaishouSite.looksLikeChallengePage('<html>请求频繁</html>'),
        isTrue,
      );
    });

    test('detects slider verification from structured initial state', () {
      const html = '''
        <script>
          window.__INITIAL_STATE__={"liveroom":{"playList":[{"errorType":{"type":400002,"title":"请完成滑块验证","content":""}}]}};
        </script>
      ''';
      expect(KuaishouSite.looksLikeChallengePage(html), isTrue);
    });
    test('does not classify a normal room page as challenge', () {
      expect(
        KuaishouSite.looksLikeChallengePage(
          '<script>window.__INITIAL_STATE__={};</script>',
        ),
        isFalse,
      );
    });
  });

  group('KuaishouSite anonymous page danmaku credentials', () {
    test('user enter reuses credentials embedded in the anonymous room page',
        () async {
      final anonymousDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouLivePage(
                    roomId: 'anon-credential-room',
                    includeDanmakuCredentials: true,
                  ),
                ),
              );
            },
          ),
        );
      var authenticatedRequests = 0;
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              authenticatedRequests += 1;
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouLivePage(roomId: 'anon-credential-room'),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(
        anonymousDio: anonymousDio,
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
        searchCoordinator: KuaishouRequestCoordinator(),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );

      final detail = await KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'anon-credential-room'),
      );
      final args = detail.danmakuData;

      // 匿名房间页已带凭证：弹幕可立即连接，无需认证页补抓。
      expect(args, isA<KuaishouDanmakuArgs>());
      final danmakuArgs = args as KuaishouDanmakuArgs;
      expect(danmakuArgs.hasConnectionInfo, isTrue);
      expect(danmakuArgs.token, 'secret-token');
      expect(danmakuArgs.liveStreamId, 'stream-anon-credential-room');
      expect(danmakuArgs.websocketUrls, ['wss://example.com/live']);
      expect(danmakuArgs.cookie, contains('primary-token'));
      expect(authenticatedRequests, 0, reason: '页面凭证可用时不应再发认证请求');
    });

    test('stopped danmaku skips follow-up requests after a late handshake',
        () async {
      final handshake = Completer<RequestInterceptorHandler>();
      late RequestOptions handshakeOptions;
      var subsequentRequests = 0;
      final anonymousDio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          handler.resolve(Response<String>(
            requestOptions: options,
            statusCode: 200,
            data: _kuaishouLivePage(roomId: 'late-handshake-room'),
          ));
        }));
      final authenticatedDio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          handshakeOptions = options;
          handshake.complete(handler);
        }));
      final interceptors = HttpClient.instance.dio.interceptors;
      final unexpected = InterceptorsWrapper(onRequest: (options, handler) {
        subsequentRequests++;
        handler.resolve(Response<String>(
          requestOptions: options,
          statusCode: 200,
          data: '{}',
        ));
      });
      interceptors.add(unexpected);
      addTearDown(() => interceptors.remove(unexpected));

      final coordinator =
          KuaishouRequestCoordinator(minInterval: Duration.zero);
      final site = KuaishouSite(
        anonymousDio: anonymousDio,
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: coordinator,
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );
      final detail = await KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'late-handshake-room'),
      );
      final danmaku = KuaishouDanmaku(autoRefreshEmoji: false);
      final started = danmaku.start(detail.danmakuData);
      final handler = await handshake.future;
      await danmaku.stop();
      handler.resolve(Response<String>(
        requestOptions: handshakeOptions,
        statusCode: 200,
        data: '<html>incomplete room page</html>',
      ));
      await started;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(coordinator.inFlightCount, 0);
      expect(coordinator.queuedCount, 0);
      expect(subsequentRequests, 0);
      expect(danmaku.status, KuaishouDanmakuStatus.idle);
    });

    test('credential resolver succeeds without playback urls on the page',
        () async {
      final anonymousDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouLivePage(
                    roomId: 'lazy-credential-room',
                    includePlayback: true,
                  ),
                ),
              );
            },
          ),
        );
      // 认证页（Cookie 握手返回的房间页）已确认开播、带凭证，
      // 但 playUrls 尚未下发（冷启动窗口）。
      final authenticatedDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: _kuaishouLivePage(
                    roomId: 'lazy-credential-room',
                    includePlayback: false,
                    includeDanmakuCredentials: true,
                  ),
                ),
              );
            },
          ),
        );
      final site = KuaishouSite(
        anonymousDio: anonymousDio,
        authenticatedDioFactory: () => authenticatedDio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
        searchCoordinator: KuaishouRequestCoordinator(),
      )..activateAccountSession(
          sessionKey: 'primary',
          cookie: 'kuaishou.live.web_st=primary-token',
          kww: '',
        );

      final detail = await KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'lazy-credential-room'),
      );
      final args = detail.danmakuData as KuaishouDanmakuArgs;
      expect(args.hasConnectionInfo, isFalse, reason: '匿名页无凭证走迟解析');

      final resolved = await args.credentialResolver!();
      expect(resolved, isNotNull);
      expect(resolved!.hasConnectionInfo, isTrue,
          reason: '凭证解析不应要求认证页携带 playUrls');
      expect(resolved.token, 'secret-token');
    });

    test('normalizes websocket URL shapes and filters invalid entries',
        () async {
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          handler.resolve(Response<String>(
            requestOptions: options,
            statusCode: 200,
            data:
                '''<script>window.__INITIAL_STATE__={"liveroom":{"token":"room-token","webSocketUrls":"wss://one.example/live","webSocketInfo":{"webSocketAddresses":["wss://one.example/live","ws://two.example/live","https://bad.example/live","not-a-url"]},"playList":[{"isLiving":true,"author":{"id":"shape-room","name":"主播"},"liveStream":{"id":"stream-shape-room","playUrls":{"h264":{"url":"https://example.com/live.flv"}}}}]}};</script>''',
          ));
        }));
      // 进房走匿名房间页优先路径：凭证与地址形状必须全部来自该页面；
      // authenticatedDioFactory 复用同一个假 Dio，避免真实网络请求。
      final site = KuaishouSite(
        anonymousDio: dio,
        authenticatedDioFactory: () => dio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'test',
          cookie: 'kuaishou.live.web_st=test-token',
          kww: '',
        );

      final detail = await KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'shape-room'),
      );
      final args = detail.danmakuData as KuaishouDanmakuArgs;
      expect(args.websocketUrls, [
        'wss://one.example/live',
        'ws://two.example/live',
      ]);
    });

    test('websocketinfo distinguishes missing data, valid data and limits',
        () async {
      Map<String, dynamic> response = {
        'data': {'result': 2}
      };
      var requests = 0;
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
          handler.resolve(Response<String>(
            requestOptions: options,
            statusCode: 200,
            // 页面带可播放地址但不带弹幕凭证：迟解析链路才会挂上
            // credentialResolver，再由 websocketinfo 补齐 token 与地址。
            data: _kuaishouLivePage(roomId: 'api-room'),
          ));
        }));
      // websocketinfo 走 HttpClient.instance（不是站点 Dio），必须单独拦截，
      // 否则该请求会真正打到线上。
      final websocketInfoInterceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          if (!options.uri.path.contains('websocketinfo')) {
            handler.next(options);
            return;
          }
          requests++;
          handler.resolve(Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: response,
          ));
        },
      );
      HttpClient.instance.dio.interceptors.add(websocketInfoInterceptor);
      addTearDown(
        () => HttpClient.instance.dio.interceptors
            .remove(websocketInfoInterceptor),
      );
      final site = KuaishouSite(
        anonymousDio: dio,
        authenticatedDioFactory: () => dio,
        coordinator: KuaishouRequestCoordinator(
          minInterval: Duration.zero,
          maxJitter: Duration.zero,
        ),
      )..activateAccountSession(
          sessionKey: 'test',
          cookie: 'kuaishou.live.web_st=test-token',
          kww: '',
        );

      final detail = await KuaishouRequestTrace.run(
        KuaishouRequestSource.userEnter,
        () => site.getRoomDetail(roomId: 'api-room'),
      );
      final args = detail.danmakuData as KuaishouDanmakuArgs;
      expect(args.hasConnectionInfo, isFalse, reason: '匿名页无凭证走迟解析');

      expect(await args.credentialResolver!(), isNull);
      expect(site.coordinator.inCooldown, isFalse);

      response = {
        'data': {
          'token': 'api-token',
          'webSocketAddresses': 'wss://api.example/live',
        },
      };
      final resolved = await args.credentialResolver!();
      expect(resolved, isNotNull);
      expect(resolved!.token, 'api-token');
      expect(resolved.websocketUrls, ['wss://api.example/live']);

      response = {
        'data': {'result': 400010}
      };
      await expectLater(
        args.credentialResolver!(),
        throwsA(isA<CoreError>().having((e) => e.statusCode, 'status', 429)),
      );
      expect(site.coordinator.inCooldown, isTrue);
      await expectLater(
          args.credentialResolver!(), throwsA(isA<KuaishouCooldownError>()));
      expect(requests, 3);
      expect(await site.getPlayQualites(detail: detail), isNotEmpty);
    });
  });
}

// 只模拟游客页缺少播放地址，账号回退测试不依赖线上游客页。
Dio _noPublicStream() => Dio()
  ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    handler.resolve(Response<String>(
      requestOptions: options,
      statusCode: 200,
      data: _kuaishouLivePage(
        roomId: options.uri.pathSegments.last,
        includePlayback: false,
      ),
    ));
  }));

String _kuaishouLivePage({
  required String roomId,
  bool includeDanmakuCredentials = false,
  bool includePlayback = true,
}) {
  final playUrls = includePlayback
      ? '"playUrls":{"h264":{"adaptationSet":{"representation":[{"name":"高清","url":"https://example.com/$roomId.flv"}]}}}'
      : '"playUrls":{}';
  return '''<script>window.__INITIAL_STATE__={"liveroom":{"token":"${includeDanmakuCredentials ? 'secret-token' : ''}","websocketUrls":[${includeDanmakuCredentials ? '"wss://example.com/live"' : ''}],"playList":[{"isLiving":true,"author":{"id":"$roomId","name":"主播"},"liveStream":{"id":"stream-$roomId",$playUrls}}]}};</script>''';
}

String _kuaishouOfflinePage({required String roomId}) {
  return '''<script>window.__INITIAL_STATE__={"liveroom":{"playList":[{"isLiving":false,"author":{"id":"$roomId","name":"主播"},"liveStream":{"id":"","playUrls":{}}}]}};</script>''';
}

String _kuaishouRateLimitedPage({required String roomId}) {
  return '''<script>window.__INITIAL_STATE__={"liveroom":{"playList":[{"isLiving":false,"author":{},"liveStream":{},"gameInfo":{},"errorType":{"type":2,"title":"请求过快，请稍后重试","content":"浏览其他内容","url":"/u/$roomId"}}]}};</script>''';
}
