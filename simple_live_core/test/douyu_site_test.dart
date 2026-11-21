import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

LiveRoomDetail _detail() => LiveRoomDetail(
      roomId: '1',
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: true,
      url: '',
      data: 'sign=expired',
    );

LivePlayQuality _quality(List<String> cdns, {int rate = 0}) =>
    LivePlayQuality(quality: 'test', data: DouyuPlayData(rate, cdns));

String _scriptResponse(String script) => jsonEncode({
      'data': {'room1': script},
    });

Map<String, dynamic> _playbackResponse(String streamName) => {
      'data': {
        'rtmp_url': 'https://cdn.example/live',
        'rtmp_live': streamName,
      },
    };

Matcher _responseError(String message) => isA<CoreError>()
    .having((error) => error.kind, 'kind', CoreErrorKind.response)
    .having((error) => error.message, 'message', message);

void main() {
  late DouyuSite site;
  late Interceptor interceptor;
  late String scriptResponse;
  late FutureOr<Object> Function(Map<String, String>) playbackResponse;
  late List<RequestOptions> scriptRequests;
  late List<Map<String, String>> playArgs;
  late List<(String, String)> signCalls;

  setUpAll(() => CoreLog.requestLogType = RequestLogType.none);

  setUp(() {
    scriptResponse = _scriptResponse('fresh-script');
    playbackResponse = (_) => _playbackResponse('video.flv');
    scriptRequests = [];
    playArgs = [];
    signCalls = [];
    site = DouyuSite(playbackSigner: (script, roomId) {
      signCalls.add((script, roomId));
      return 'sign=$script';
    });
    interceptor = InterceptorsWrapper(onRequest: (options, handler) async {
      final Object response;
      switch (options.uri.path) {
        case '/swf_api/homeH5Enc':
          scriptRequests.add(options);
          response = scriptResponse;
        case '/lapi/live/getH5Play/1':
          final args = Uri.splitQueryString(options.data as String);
          playArgs.add(args);
          response = await playbackResponse(args);
        default:
          handler.next(options);
          return;
      }
      handler.resolve(Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: response,
      ));
    });
    HttpClient.instance.dio.interceptors.add(interceptor);
  });

  tearDown(() => HttpClient.instance.dio.interceptors.remove(interceptor));

  test('refreshes the signature each time with the same room detail', () async {
    final detail = _detail();

    final first = await site.getPlayUrls(
      detail: detail,
      quality: _quality(['first', 'second']),
    );
    scriptResponse = _scriptResponse('new-script');
    final second = await site.getPlayUrls(
      detail: detail,
      quality: _quality(['first', 'second'], rate: 2),
    );

    expect(first.urls, hasLength(2));
    expect(second.urls, hasLength(2));
    expect(scriptRequests, hasLength(2));
    for (final request in scriptRequests) {
      expect(request.method, 'GET');
      expect(request.uri.queryParameters, {'rids': detail.roomId});
    }
    expect(signCalls, [('fresh-script', '1'), ('new-script', '1')]);
    expect(playArgs, [
      {'sign': 'fresh-script', 'cdn': 'first', 'rate': '0'},
      {'sign': 'fresh-script', 'cdn': 'second', 'rate': '0'},
      {'sign': 'new-script', 'cdn': 'first', 'rate': '2'},
      {'sign': 'new-script', 'cdn': 'second', 'rate': '2'},
    ]);
  });

  test(
    'fetches CDN URLs concurrently, preserving order and tolerating errors',
    () async {
      final allStarted = Completer<void>();
      var started = 0;
      playbackResponse = (args) async {
        if (++started == 3) {
          allStarted.complete();
        }
        await allStarted.future;
        return switch (args['cdn']) {
          'first' => _playbackResponse('first.flv'),
          'third' => _playbackResponse('third.flv'),
          _ => {'data': {}},
        };
      };

      final result = await site.getPlayUrls(
        detail: _detail(),
        quality: _quality(['first', 'failed', 'third']),
      );

      expect(scriptRequests, hasLength(1));
      expect(result.urls, [
        'https://cdn.example/live/first.flv',
        'https://cdn.example/live/third.flv',
      ]);
    },
  );

  test('rethrows the first error when every CDN request fails', () async {
    playbackResponse =
        (args) => args['cdn'] == 'first' ? {'data': {}} : {'data': []};

    await expectLater(
      site.getPlayUrls(
          detail: _detail(), quality: _quality(['first', 'second'])),
      throwsA(_responseError('斗鱼取流响应缺少可播放地址')),
    );
    expect(playArgs, hasLength(2));
  });

  test('skips signing when there are no CDNs', () async {
    final result = await site.getPlayUrls(
      detail: _detail(),
      quality: _quality([]),
    );
    expect(result.urls, isEmpty);
    expect(scriptRequests, isEmpty);
    expect(playArgs, isEmpty);
  });

  test('reports a missing or blank room script before requesting a URL',
      () async {
    for (final response in ['{"data":{}}', _scriptResponse(' ')]) {
      scriptResponse = response;
      await expectLater(
        site.getPlayUrls(
            detail: _detail(), quality: _quality(['first', 'second'])),
        throwsA(_responseError('斗鱼取流响应缺少签名脚本')),
      );
    }
    expect(scriptRequests, hasLength(2));
    expect(signCalls, isEmpty);
    expect(playArgs, isEmpty);
  });

  test('reports malformed sign script JSON', () async {
    scriptResponse = '<html></html>';
    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: _quality(['first'])),
      throwsA(_responseError('斗鱼签名脚本响应格式错误')),
    );
    expect(playArgs, isEmpty);
  });

  group('single Douyu playback URL', () {
    Future<String> getPlayUrl() =>
        site.getPlayUrl('1', 'sign=expired', 0, 'first');

    test('uses a fresh signature, joins the base and decodes the query',
        () async {
      playbackResponse = (_) => {
            'data': {
              'rtmp_url': ' https://cdn.example/live// ',
              'rtmp_live': ' video.flv?a=1&amp;b=2 ',
            },
          };
      expect(await getPlayUrl(), 'https://cdn.example/live/video.flv?a=1&b=2');
      expect(scriptRequests, hasLength(1));
      expect(playArgs.single['sign'], 'fresh-script');
    });

    test('reports malformed playback response data', () async {
      playbackResponse = (_) => {'data': []};
      await expectLater(getPlayUrl(), throwsA(_responseError('斗鱼取流响应格式错误')));
    });

    test('reports either missing playback address field', () async {
      for (final data in [
        {'rtmp_url': 'https://cdn.example/live'},
        {'rtmp_live': 'video.flv'},
        {'rtmp_url': 'https://cdn.example/live', 'rtmp_live': ' &nbsp; '},
      ]) {
        playbackResponse = (_) => {'data': data};
        await expectLater(
          getPlayUrl(),
          throwsA(_responseError('斗鱼取流响应缺少可播放地址')),
        );
      }
    });

    test('rejects a relative playback address', () async {
      playbackResponse = (_) => {
            'data': {'rtmp_url': 'invalid', 'rtmp_live': 'video.flv'},
          };
      await expectLater(getPlayUrl(), throwsA(_responseError('斗鱼取流响应的播放地址无效')));
    });
  });
}
