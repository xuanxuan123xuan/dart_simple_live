import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_client.dart';

void main() {
  test('uses valid poll cookies without requesting the callback', () async {
    final client = _client((request) {
      expect(request.uri.host, 'passport.bilibili.com');
      expect(request.uri.path, endsWith('/poll'));
      expect(request.queryParameters['qrcode_key'], 'fixture');
      return _poll(
        callback: 'https://passport.biligame.com/crossDomain',
        cookies: ['SESSDATA=direct; Domain=.bilibili.com', 'bili_jct=csrf'],
      );
    });

    expect(await client.poll('fixture'),
        (code: 0, cookie: 'SESSDATA=direct; bili_jct=csrf'));
  });

  test('collects cookies across trusted redirects and handles combined fields',
      () async {
    final requested = <String>[];
    final client = _client((request) {
      requested.add('${request.uri.host}${request.uri.path}');
      expect(request.headers.containsKey('Cookie'), isFalse);
      switch (request.uri.path) {
        case '/x/passport-login/web/qrcode/poll':
          return _poll(
            callback:
                'https://passport.biligame.com/crossDomain?ticket=fixture',
            cookies: ['DedeUserID=42'],
          );
        case '/crossDomain':
          expect(request.uri.queryParameters['ticket'], 'fixture');
          return _redirect('/continue');
        case '/continue':
          return _redirect('https://account.bilibili.com/complete');
        case '/complete':
          return _redirect('https://www.bilibili.com/', cookies: [
            'SESSDATA=token%2Cpart%3D; Expires=Thu, 01 Jan 2099 10:00:00 GMT; '
                'Domain=.bilibili.com; Path=/,bili_jct=csrf; Domain=bilibili.com',
          ]);
        default:
          fail('Unexpected request: ${request.uri.path}');
      }
    });

    expect(await client.poll('fixture'), (
      code: 0,
      cookie: 'DedeUserID=42; SESSDATA=token%2Cpart%3D; bili_jct=csrf'
    ));
    expect(requested, [
      'passport.bilibili.com/x/passport-login/web/qrcode/poll',
      'passport.biligame.com/crossDomain',
      'passport.biligame.com/continue',
      'account.bilibili.com/complete',
    ]);
  });

  test('accepts a valid session set by the game passport', () async {
    final client = _client((request) {
      if (request.uri.host == 'passport.bilibili.com') {
        return _poll(callback: 'https://passport.biligame.com/crossDomain');
      }
      expect(request.uri.host, 'passport.biligame.com');
      return _redirect('https://www.bilibili.com/', cookies: [
        'SESSDATA=game; Domain=.biligame.com',
      ]);
    });

    expect(await client.poll('fixture'), (code: 0, cookie: 'SESSDATA=game'));
  });

  for (final callback in [
    'https://passport.bilibili.com.example.com/complete',
    'http://passport.bilibili.com/complete',
    'https://passport.bilibili.com:8443/complete',
    'https://user@passport.bilibili.com/complete',
  ]) {
    test('blocks untrusted callback $callback before sending a request',
        () async {
      final client = _client((request) {
        expect(request.uri.path, endsWith('/poll'));
        return _poll(callback: callback);
      });

      await expectLater(client.poll('fixture'), throwsFormatException);
    });
  }

  test('blocks an untrusted redirect after visiting a trusted callback',
      () async {
    final client = _client((request) {
      if (request.uri.path.endsWith('/poll')) {
        return _poll(callback: 'https://passport.biligame.com/crossDomain');
      }
      expect(request.uri.host, 'passport.biligame.com');
      expect(request.uri.path, '/crossDomain');
      return _redirect('//example.com/complete');
    });

    await expectLater(client.poll('fixture'), throwsFormatException);
  });

  const invalidSessions = {
    'unrelated domain': 'SESSDATA=wrong-site; Domain=.biligame.com',
    'different subdomain':
        'SESSDATA=wrong-subdomain; Domain=account.bilibili.com',
    'past expiry': 'SESSDATA=expired; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
    'zero max age':
        'SESSDATA=deleted; Max-Age=0; Expires=Thu, 01 Jan 2099 10:00:00 GMT',
    'empty value': 'SESSDATA=',
    'empty quoted value': 'SESSDATA=""',
    'unrelated cookie': 'bili_jct=csrf',
  };
  for (final entry in invalidSessions.entries) {
    test('rejects invalid SESSDATA with ${entry.key}', () async {
      final client = _client((request) => _poll(cookies: [entry.value]));
      await expectLater(client.poll('fixture'), throwsFormatException);
    });
  }

  test('an expired poll cookie falls back to a valid callback session',
      () async {
    final client = _client((request) {
      if (request.uri.path.endsWith('/poll')) {
        return _poll(
          callback: 'https://account.bilibili.com/complete',
          cookies: [invalidSessions['past expiry']!],
        );
      }
      return ResponseBody.fromString('', 200, headers: {
        'set-cookie': ['SESSDATA=fresh; Domain=bilibili.com'],
      });
    });

    expect(await client.poll('fixture'), (code: 0, cookie: 'SESSDATA=fresh'));
  });

  test('reports an expired QR without collecting cookies', () async {
    final client = _client((request) {
      expect(request.uri.path, endsWith('/poll'));
      return _poll(
        code: 86038,
        callback: 'https://passport.biligame.com/crossDomain',
        cookies: ['SESSDATA=ignored'],
      );
    });

    expect(await client.poll('fixture'), (code: 86038, cookie: null));
  });
}

BilibiliQrLoginClient _client(ResponseBody Function(RequestOptions) respond) {
  final dio = Dio()..httpClientAdapter = _FixtureAdapter(respond);
  return BilibiliQrLoginClient(dio: dio);
}

ResponseBody _poll({
  int code = 0,
  String? callback,
  List<String> cookies = const [],
}) {
  return ResponseBody.fromString(
    jsonEncode({
      'code': 0,
      'data': {'code': code, 'url': callback},
    }),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      'set-cookie': cookies,
    },
  );
}

ResponseBody _redirect(String location, {List<String> cookies = const []}) {
  return ResponseBody.fromString('', 302, headers: {
    'location': [location],
    'set-cookie': cookies,
  });
}

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.respond);

  final ResponseBody Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(options.followRedirects, isFalse);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}
