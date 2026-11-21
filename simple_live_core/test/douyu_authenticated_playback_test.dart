import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

final _now = DateTime.utc(2026, 11, 21);
const _credentials = 'dy_did=fixture-device; LTP0=fixture-refresh';

String _jwt(Duration offset) {
  final seconds = _now.add(offset).millisecondsSinceEpoch ~/ 1000;
  final claims = base64Url.encode(utf8.encode('{"exp":$seconds}'));
  return 'fixture.$claims.fixture';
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
      data: 'sign=old',
    );

Map<String, dynamic> _stream(int rate) => {
      'error': 0,
      'data': {
        'rate': rate,
        'rtmp_url': 'https://cdn.example/live',
        'rtmp_live': 'test.flv',
        'multirates': [
          {'name': '原画', 'rate': 0},
          {'name': '蓝光4M', 'rate': 4},
        ],
        'cdnsWithName': [
          {'cdn': 'first'},
        ],
      },
    };

void main() {
  late DouyuSite site;
  late Interceptor interceptor;
  late List<RequestOptions> requests;
  late Map<String, List<String>> refreshHeaders;
  late Completer<void>? encryptionGate;
  late Completer<void>? encryptionStarted;
  late bool rejectAccount;

  setUp(() {
    CoreLog.requestLogType = RequestLogType.none;
    site = DouyuSite(clock: () => _now, playbackSigner: (_, __) => 'sign=new');
    requests = [];
    refreshHeaders = {};
    encryptionGate = null;
    encryptionStarted = null;
    rejectAccount = false;
    interceptor = InterceptorsWrapper(onRequest: (request, handler) async {
      requests.add(request);
      final Object body;
      switch (request.uri.path) {
        case '/swf_api/homeH5Enc':
          body = '{"data":{"room1":"script"}}';
        case '/lapi/passport/iframe/safeAuth':
          body = {'error': 0};
        case '/wgapi/livenc/liveweb/websec/getEncryption':
          encryptionStarted?.complete();
          await encryptionGate?.future;
          body = {
            'error': 0,
            'data': {
              'key': 'descriptor-key',
              'rand_str': 'descriptor-salt',
              'enc_time': '1000',
              'is_special': '1',
              'expire_at': _now.millisecondsSinceEpoch ~/ 1000 + 60,
              'enc_data': 'descriptor/data=',
            },
          };
        case '/lapi/live/getH5PlayV1/1':
          body = rejectAccount ? {'error': 401} : _stream(4);
        case '/lapi/live/getH5Play/1':
          body = _stream(4);
        default:
          handler.next(request);
          return;
      }
      handler.resolve(
          Response<dynamic>(
            requestOptions: request,
            statusCode: 200,
            data: body,
            headers: Headers.fromMap(
              request.uri.path.endsWith('/safeAuth') ? refreshHeaders : {},
            ),
          ),
          true);
    });
    HttpClient.instance.dio.interceptors.add(interceptor);
  });

  tearDown(() {
    HttpClient.instance.dio.interceptors.remove(interceptor);
    CoreLog.onPrintLog = null;
    CoreLog.requestLogType = RequestLogType.none;
  });

  test('guest gets qualities and streams using fresh guest signatures',
      () async {
    final detail = _detail();
    final qualities = await site.getPlayQualites(detail: detail);
    final result =
        await site.getPlayUrls(detail: detail, quality: qualities.first);
    expect(result.displayQuality(qualities.first), '蓝光4M');
    expect(requests.map((value) => value.uri.path), [
      '/swf_api/homeH5Enc',
      '/lapi/live/getH5Play/1',
      '/swf_api/homeH5Enc',
      '/lapi/live/getH5Play/1',
    ]);
    expect(
        requests.every((request) => request.headers['Cookie'] == null), isTrue);
  });

  test('V1 signs with account DID and reports the returned rate', () async {
    final logs = <String>[];
    CoreLog.requestLogType = RequestLogType.all;
    CoreLog.onPrintLog = (_, message) => logs.add(message);
    site.cookie =
        '$_credentials; acf_jwt_token=${_jwt(const Duration(hours: 1))}';
    final detail = _detail();
    final quality = (await site.getPlayQualites(detail: detail)).first;
    final result = await site.getPlayUrls(detail: detail, quality: quality);

    expect(quality.quality, '原画');
    expect(result.displayQuality(quality), '蓝光4M');
    expect(result.urls, ['https://cdn.example/live/test.flv']);
    expect(requests.first.queryParameters['did'], 'fixture-device');
    expect(requests.first.headers['Cookie'], site.cookie);
    expect(requests.where((value) => value.uri.path.endsWith('/getEncryption')),
        hasLength(1));
    final body = Uri.splitQueryString(requests.last.data as String);
    expect(body['enc_data'], 'descriptor/data=');
    expect(body['auth'], hasLength(32));
    final text = logs.join('\n');
    expect(text, isNotEmpty);
    for (final secret in [
      site.cookie,
      'fixture-refresh',
      'descriptor-key',
      body['auth']!
    ]) {
      expect(text, isNot(contains(secret)));
    }
  });

  test('renews an expired session before requesting authenticated playback',
      () async {
    site.cookie =
        '$_credentials; acf_jwt_token=${_jwt(const Duration(seconds: -1))}';
    final refreshed = _jwt(const Duration(hours: 1));
    refreshHeaders = {
      'set-cookie': ['acf_jwt_token=$refreshed; Path=/; Secure']
    };
    final saved = <String>[];
    site.onCookieRefreshed = (cookie) async => saved.add(cookie);
    await site.getPlayQualites(detail: _detail());
    expect(requests.first.uri.path, endsWith('/safeAuth'));
    expect(requests.last.uri.path, '/lapi/live/getH5PlayV1/1');
    expect(saved.single, site.cookie);
    expect(requests.last.headers['Cookie'], contains(refreshed));
  });

  test('uses guest playback if the account expired and renewal failed',
      () async {
    site.cookie =
        '$_credentials; acf_jwt_token=${_jwt(const Duration(seconds: -1))}';
    await site.getPlayQualites(detail: _detail());
    expect(requests.map((request) => request.uri.path), [
      '/lapi/passport/iframe/safeAuth',
      '/swf_api/homeH5Enc',
      '/lapi/live/getH5Play/1',
    ]);
    expect(requests.last.headers['Cookie'], isNull);
  });

  test('retries as a guest when authenticated playback is rejected', () async {
    site.cookie =
        '$_credentials; acf_jwt_token=${_jwt(const Duration(hours: 1))}';
    rejectAccount = true;
    await site.getPlayQualites(detail: _detail());
    expect(requests.last.uri.path, '/lapi/live/getH5Play/1');
    expect(requests.last.headers['Cookie'], isNull);
  });

  test('logout invalidates in-flight account requests and keeps guest playback',
      () async {
    site.cookie =
        '$_credentials; acf_jwt_token=${_jwt(const Duration(hours: 1))}';
    encryptionGate = Completer<void>();
    encryptionStarted = Completer<void>();
    final pending = site.getPlayQualites(detail: _detail());
    final cancelled = expectLater(pending, throwsA(isA<CoreCancelledError>()));
    await encryptionStarted!.future;
    site.cookie = '';
    encryptionGate!.complete();
    await cancelled;

    await site.getPlayQualites(detail: _detail());
    expect(requests.map((request) => request.uri.path), [
      '/wgapi/livenc/liveweb/websec/getEncryption',
      '/swf_api/homeH5Enc',
      '/lapi/live/getH5Play/1',
    ]);
    expect(requests.last.headers['Cookie'], isNull);
  });
}
