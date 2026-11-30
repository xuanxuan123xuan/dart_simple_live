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
    );

String _jwt(DateTime expiry) {
  final payload = base64Url
      .encode(utf8
          .encode(jsonEncode({'exp': expiry.millisecondsSinceEpoch ~/ 1000})))
      .replaceAll('=', '');
  return 'header.$payload.signature';
}

void main() {
  test('authenticated playback reports the server-selected quality', () async {
    final now = DateTime.utc(2026, 11, 21);
    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      if (request.uri.path.endsWith('/getEncryption')) {
        handler.resolve(Response<dynamic>(
          requestOptions: request,
          statusCode: 200,
          data: {
            'error': 0,
            'data': {
              'key': 'key',
              'rand_str': 'seed',
              'enc_time': 1,
              'is_special': 1,
              'expire_at': now.millisecondsSinceEpoch ~/ 1000 + 60,
              'enc_data': 'encrypted',
            },
          },
        ));
        return;
      }
      if (request.uri.path.endsWith('/getH5PlayV1/1')) {
        handler.resolve(Response<dynamic>(
          requestOptions: request,
          statusCode: 200,
          data: {
            'error': 0,
            'data': {
              'rtmp_url': 'https://cdn.example/live',
              'rtmp_live': 'stream.flv',
              'rate': 4,
              'multirates': [
                {'rate': 0, 'name': '原画'},
                {'rate': 4, 'name': '蓝光4M'},
              ],
            },
          },
        ));
        return;
      }
      handler.next(request);
    });
    HttpClient.instance.dio.interceptors.add(interceptor);
    try {
      final site = DouyuSite(clock: () => now)
        ..cookie =
            'dy_did=device; acf_uid=17; acf_jwt_token=${_jwt(now.add(const Duration(hours: 1)))}';
      final result = await site.getPlayUrls(
        detail: _detail(),
        quality: LivePlayQuality(
          quality: '原画',
          data: DouyuPlayData(0, ['cdn-a']),
        ),
      );

      expect(result.urls, ['https://cdn.example/live/stream.flv']);
      expect(result.actualQuality?.quality, '蓝光4M');
      expect(
        requests.any((request) => request.uri.path.endsWith('/getEncryption')),
        isTrue,
      );
    } finally {
      HttpClient.instance.dio.interceptors.remove(interceptor);
    }
  });
}
