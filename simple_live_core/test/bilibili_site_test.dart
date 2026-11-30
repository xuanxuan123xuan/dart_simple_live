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

Map<String, dynamic> _hevcPlayUrl() => {
      'stream': [
        {
          'format': [
            {
              'codec': [
                {
                  'base_url': '/live/stream.m3u8',
                  'url_info': [
                    {
                      'host': 'https://cdn.example',
                      'extra': '?codec=1',
                    },
                  ],
                },
              ],
            },
          ],
        },
      ],
    };

/// A stream Bilibili still returns after the anchor stopped pushing: these
/// three fields together mean there is no content behind the address.
Map<String, dynamic> _stoppedPushingCodec({
  bool isPushing = false,
  String videoBase = '',
  String mediaInfo = '',
  String host = 'https://dead.example',
}) =>
    {
      'codec_name': 'avc',
      'is_pushing': isPushing,
      'video_codecs': {'base': videoBase, 'video_codec': ''},
      'media_info': mediaInfo,
      'base_url': '/live-bvc/123/stream.m3u8',
      'current_qn': 10000,
      'accept_qn': [10000],
      'url_info': [
        {'host': host, 'extra': '?deadline=1'},
      ],
    };

Map<String, dynamic> _pushingCodec({String host = 'https://live.example'}) =>
    _stoppedPushingCodec(
      isPushing: true,
      videoBase: 'avc1.640028',
      mediaInfo: 'aWQ9NzI2cA==',
      host: host,
    );

Map<String, dynamic> _playUrlOf(List<Map<String, dynamic>> codecs) => {
      'stream': [
        {
          'protocol_name': 'http_stream',
          'format': [
            {'format_name': 'fmp4', 'codec': codecs},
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

  test('requests AVC and HEVC and reads the HEVC stream URL', () async {
    interceptor.response = _response(playUrl: _hevcPlayUrl());

    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality(),
    );

    expect(result.urls, ['https://cdn.example/live/stream.m3u8?codec=1']);
    expect(interceptor.requests, hasLength(1));
    expect(interceptor.requests.single.uri.queryParameters['codec'], '0,1');
  });

  test('reports a CoreError when Bilibili returns a null playurl', () async {
    interceptor.response = _response(playUrl: null);

    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: _quality()),
      throwsA(isA<CoreError>()),
    );
  });

  test('reports a CoreError for empty or malformed stream structures',
      () async {
    for (final playUrl in <dynamic>[
      {'stream': <dynamic>[]},
      {
        'stream': [
          {'format': 'invalid'},
        ],
      },
    ]) {
      interceptor.response = _response(playUrl: playUrl);

      await expectLater(
        site.getPlayUrls(detail: _detail(), quality: _quality()),
        throwsA(isA<CoreError>()),
      );
    }
  });

  test('drops addresses of a room that is live but not pushing', () async {
    interceptor.response = _response(
      playUrl: _playUrlOf([
        _stoppedPushingCodec(),
        _stoppedPushingCodec(host: 'https://dead2.example'),
      ]),
    );

    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: _quality()),
      throwsA(isA<CoreError>().having(
        (e) => e.message,
        'message',
        '主播暂未推流或直播已结束，请稍后重试',
      )),
    );
  });

  test('keeps pushing addresses next to a stopped one', () async {
    interceptor.response = _response(
      playUrl: _playUrlOf([
        _stoppedPushingCodec(),
        _pushingCodec(),
      ]),
    );

    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality(),
    );

    expect(result.urls, hasLength(1));
    expect(result.urls.single, startsWith('https://live.example'));
  });

  test('reports stopped pushing even when the stopped stream has no base url',
      () async {
    // The real room leaves these fields empty; the same message must appear
    // even when base_url is missing too.
    final codec = _stoppedPushingCodec()..['base_url'] = '';
    interceptor.response = _response(playUrl: _playUrlOf([codec]));

    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: _quality()),
      throwsA(isA<CoreError>().having(
        (e) => e.message,
        'message',
        '主播暂未推流或直播已结束，请稍后重试',
      )),
    );
  });

  test('keeps addresses when the pushing flag is missing', () async {
    // A missing flag means the response shape changed, not that pushing
    // stopped; filtering then would break rooms that still play fine.
    final codec = _stoppedPushingCodec()..remove('is_pushing');
    interceptor.response = _response(playUrl: _playUrlOf([codec]));

    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality(),
    );

    expect(result.urls, hasLength(1));
  });

  test('keeps addresses whose video codec is still described', () async {
    interceptor.response = _response(
      playUrl: _playUrlOf([
        _stoppedPushingCodec(videoBase: 'hvc1.1.6.L120', mediaInfo: ''),
      ]),
    );

    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality(),
    );

    expect(result.urls, hasLength(1));
  });
}
