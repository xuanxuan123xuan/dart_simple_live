import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

class _PlayInfoInterceptor extends Interceptor {
  dynamic response;
  final requests = <RequestOptions>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.uri.path.contains('/xlive/web-room/v2/index/getRoomPlayInfo')) {
      requests.add(options);
      handler.resolve(
        Response<dynamic>(
          requestOptions: options,
          statusCode: 200,
          data: response,
        ),
      );
      return;
    }
    handler.next(options);
  }
}

LiveRoomDetail _detail() => LiveRoomDetail(
      roomId: '1939021227',
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: true,
      url: '',
    );

LivePlayQuality _quality() => LivePlayQuality(quality: '原画', data: 10000);

Map<String, dynamic> _response({dynamic playUrl}) => {
      'code': 0,
      'data': {
        'playurl_info': {'playurl': playUrl},
      },
    };

Map<String, dynamic> _stream({
  required String codec,
  required String baseUrl,
  required List<String> hosts,
}) =>
    {
      'format': [
        {
          'codec': [
            {
              'codec_name': codec,
              'base_url': baseUrl,
              'url_info': [
                for (final host in hosts)
                  {'host': host, 'extra': '?token=signed'},
              ],
            },
          ],
        },
      ],
    };

void main() {
  late _PlayInfoInterceptor interceptor;
  late BiliBiliSite site;

  setUp(() {
    interceptor = _PlayInfoInterceptor();
    HttpClient.instance.dio.interceptors.add(interceptor);
    site = BiliBiliSite()
      ..buvid3 = 'test-buvid3'
      ..buvid4 = 'test-buvid4';
  });

  tearDown(() => HttpClient.instance.dio.interceptors.remove(interceptor));

  test('keeps H.264 URLs, request settings and CDN priority', () async {
    interceptor.response = _response(playUrl: {
      'stream': [
        _stream(
          codec: 'avc',
          baseUrl: '/live/avc.flv',
          hosts: ['https://mcdn.example', 'https://cdn.example'],
        ),
      ],
    });

    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality(),
    );

    expect(result.urls, [
      'https://cdn.example/live/avc.flv?token=signed',
      'https://mcdn.example/live/avc.flv?token=signed',
    ]);
    expect(result.headers?['referer'], 'https://live.bilibili.com');
    expect(result.headers?['user-agent'], isNotEmpty);
    expect(interceptor.requests, hasLength(1));
    expect(interceptor.requests.single.uri.queryParameters, {
      'room_id': '1939021227',
      'protocol': '0,1',
      'format': '0,2',
      'codec': '0,1',
      'platform': 'web',
      'qn': '10000',
    });
  });

  test('requests both codecs and reads an HEVC-only response', () async {
    interceptor.response = _response(playUrl: {
      'stream': [
        _stream(
          codec: 'hevc',
          baseUrl: '/live/hevc.m3u8',
          hosts: ['https://cdn.example'],
        ),
      ],
    });

    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality(),
    );

    expect(result.urls, ['https://cdn.example/live/hevc.m3u8?token=signed']);
    expect(interceptor.requests, hasLength(1));
    expect(interceptor.requests.single.uri.queryParameters['codec'], '0,1');
  });

  test('keeps both codecs available as playback lines', () async {
    interceptor.response = _response(playUrl: {
      'stream': [
        _stream(
          codec: 'avc',
          baseUrl: '/live/avc.flv',
          hosts: ['https://mcdn.example'],
        ),
        _stream(
          codec: 'hevc',
          baseUrl: '/live/hevc.m3u8',
          hosts: ['https://cdn.example'],
        ),
      ],
    });

    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality(),
    );

    expect(result.urls, [
      'https://cdn.example/live/hevc.m3u8?token=signed',
      'https://mcdn.example/live/avc.flv?token=signed',
    ]);
  });

  test('reports a CoreError when Bilibili returns a null playurl', () async {
    interceptor.response = _response(playUrl: null);

    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: _quality()),
      throwsA(isA<CoreError>()),
    );
  });

  test('reports a CoreError when no stream has a usable playback URL',
      () async {
    for (final playUrl in <dynamic>[
      {'stream': <dynamic>[]},
      {
        'stream': [
          {'format': 'invalid'},
        ],
      },
      {
        'stream': [
          _stream(codec: 'hevc', baseUrl: '', hosts: ['https://cdn.example']),
          _stream(codec: 'avc', baseUrl: '/live/avc.flv', hosts: ['']),
        ],
      },
    ]) {
      interceptor.response = _response(playUrl: playUrl);

      await expectLater(
        site.getPlayUrls(detail: _detail(), quality: _quality()),
        throwsA(isA<CoreError>().having(
          (error) => error.message,
          'message',
          contains('无法获取播放地址'),
        )),
      );
    }
  });
}
