import 'dart:async';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

class _StubDouyuSite extends DouyuSite {
  final Map<String, Future<String> Function()> responses;
  int inFlight = 0;
  int maxInFlight = 0;

  _StubDouyuSite(this.responses);

  @override
  Future<String> getPlayUrl(
    String roomId,
    String args,
    int rate,
    String cdn,
  ) async {
    inFlight += 1;
    maxInFlight = maxInFlight < inFlight ? inFlight : maxInFlight;
    try {
      return await responses[cdn]!();
    } finally {
      inFlight -= 1;
    }
  }
}

LiveRoomDetail _detail() => LiveRoomDetail(
      roomId: '1',
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: true,
      url: '',
    );

void main() {
  test('concurrently fetches CDN URLs, preserving order and tolerating errors',
      () async {
    final site = _StubDouyuSite({
      'first': () async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return 'first-url';
      },
      'failed': () async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        throw StateError('unavailable');
      },
      'third': () async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return 'third-url';
      },
    });
    final quality = LivePlayQuality(
      quality: 'test',
      data: DouyuPlayData(0, ['first', 'failed', 'third']),
    );

    final result = await site.getPlayUrls(detail: _detail(), quality: quality);

    expect(site.maxInFlight, greaterThan(1));
    expect(result.urls, ['first-url', 'third-url']);
  });

  test('rethrows the first error when every CDN request fails', () async {
    final site = _StubDouyuSite({
      'first': () async => throw StateError('first failure'),
      'second': () async => throw ArgumentError('second failure'),
    });
    final quality = LivePlayQuality(
      quality: 'test',
      data: DouyuPlayData(0, ['first', 'second']),
    );

    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: quality),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'first failure',
        ),
      ),
    );
  });

  group('Douyu playback response', () {
    late dynamic response;
    late Interceptor interceptor;

    setUp(() {
      interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path == '/lapi/live/getH5Play/1') {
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
        },
      );
      HttpClient.instance.dio.interceptors.add(interceptor);
    });

    tearDown(() => HttpClient.instance.dio.interceptors.remove(interceptor));

    Future<String> getPlayUrl() =>
        DouyuSite().getPlayUrl('1', 'sign=test', 0, 'first');

    test('joins the base and decodes the stream query', () async {
      response = {
        'data': {
          'rtmp_url': ' https://cdn.example/live// ',
          'rtmp_live': ' video.flv?a=1&amp;b=2 ',
        },
      };
      expect(await getPlayUrl(), 'https://cdn.example/live/video.flv?a=1&b=2');
    });

    test('reports malformed playback response data', () async {
      response = {'data': []};
      await expectLater(getPlayUrl(), throwsA(_responseError('斗鱼取流响应格式错误')));
    });

    test('reports either missing playback address field', () async {
      for (final data in [
        {'rtmp_url': 'https://cdn.example/live'},
        {'rtmp_live': 'video.flv'},
        {'rtmp_url': 'https://cdn.example/live', 'rtmp_live': ' &nbsp; '},
      ]) {
        response = {'data': data};
        await expectLater(
          getPlayUrl(),
          throwsA(_responseError('斗鱼取流响应缺少可播放地址')),
        );
      }
    });

    test('rejects a relative playback address', () async {
      response = {
        'data': {'rtmp_url': 'invalid', 'rtmp_live': 'video.flv'},
      };
      await expectLater(getPlayUrl(), throwsA(_responseError('斗鱼取流响应的播放地址无效')));
    });
  });
}

Matcher _responseError(String message) => isA<CoreError>()
    .having((error) => error.kind, 'kind', CoreErrorKind.response)
    .having((error) => error.message, 'message', message);
