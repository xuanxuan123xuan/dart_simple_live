import 'dart:io';

import 'package:dio/dio.dart';

class BilibiliQrLoginClient {
  BilibiliQrLoginClient({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 20),
            ));

  final Dio _dio;

  static const _passport = 'https://passport.bilibili.com';
  static const _qrEndpoint = '$_passport/x/passport-login/web/qrcode';
  static const _loginHosts = {
    'passport.bilibili.com',
    'passport.biligame.com',
    'account.bilibili.com',
    'www.bilibili.com',
  };
  static const _cookieDomains = {
    ..._loginHosts,
    'bilibili.com',
    'biligame.com'
  };
  static const _redirectCodes = {301, 302, 303, 307, 308};
  static final _cookieSeparator = RegExp(r',\s*(?=[^\s;,=]+=)');

  void close() => _dio.close(force: true);

  Future<({String url, String key})> generate(
      {CancelToken? cancelToken}) async {
    final response = await _dio.get<Object?>(
      '$_qrEndpoint/generate',
      options: Options(followRedirects: false),
      cancelToken: cancelToken,
    );
    final data = _payload(response.data);
    if (data case {'url': final String url, 'qrcode_key': final String key}
        when url.isNotEmpty && key.isNotEmpty) {
      return (url: url, key: key);
    }
    throw const FormatException('Invalid Bilibili QR challenge');
  }

  Future<({int code, String? cookie})> poll(
    String key, {
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get<Object?>(
      '$_qrEndpoint/poll',
      queryParameters: {'qrcode_key': key},
      options: Options(followRedirects: false),
      cancelToken: cancelToken,
    );
    final data = _payload(response.data);
    final code = data['code'];
    if (code is! int) {
      throw const FormatException('Invalid Bilibili QR status');
    }
    if (code != 0) {
      return (code: code, cookie: null);
    }

    final cookies = <String, Cookie>{};
    _collectCookies(cookies, response);
    if (!_hasSession(cookies)) {
      final callback = data['url'];
      if (callback is String && callback.isNotEmpty) {
        await _collectCallbackCookies(cookies, callback, cancelToken);
      }
    }
    final activeCookies = cookies.values.where(_isActive).toList();
    if (!activeCookies.any((item) => item.name == 'SESSDATA')) {
      throw const FormatException('Missing valid Bilibili session');
    }
    final cookie =
        activeCookies.map((item) => '${item.name}=${item.value}').join('; ');
    return (code: code, cookie: cookie);
  }

  Future<void> _collectCallbackCookies(
    Map<String, Cookie> cookies,
    String callback,
    CancelToken? cancelToken,
  ) async {
    var uri = Uri.parse(callback);
    for (var hop = 0; hop < 5; hop++) {
      if (uri.scheme != 'https' ||
          !_loginHosts.contains(uri.host) ||
          uri.authority.contains('@') ||
          uri.port != 443) {
        throw const FormatException('Untrusted Bilibili login URL');
      }
      final response = await _dio.getUri<List<int>>(
        uri,
        options: Options(
          headers: {'Referer': '$_passport/'},
          followRedirects: false,
          responseType: ResponseType.bytes,
          validateStatus: (code) =>
              code != null &&
              ((code >= 200 && code < 300) || _redirectCodes.contains(code)),
        ),
        cancelToken: cancelToken,
      );
      _collectCookies(cookies, response);
      if (_hasSession(cookies) ||
          !_redirectCodes.contains(response.statusCode)) {
        return;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null || location.isEmpty) {
        throw const FormatException('Missing Bilibili redirect URL');
      }
      uri = uri.resolve(location);
    }
    throw const FormatException('Too many Bilibili login redirects');
  }

  static Map<dynamic, dynamic> _payload(Object? response) {
    if (response case {'code': 0, 'data': final Map data}) {
      return data;
    }
    throw const FormatException('Invalid Bilibili QR response');
  }

  static bool _hasSession(Map<String, Cookie> cookies) {
    final session = cookies['SESSDATA'];
    return session != null && _isActive(session);
  }

  static bool _isActive(Cookie cookie) =>
      cookie.value.isNotEmpty &&
      cookie.value != '""' &&
      (cookie.expires?.isAfter(DateTime.now()) ?? true);

  static void _collectCookies(
    Map<String, Cookie> cookies,
    Response<dynamic> response,
  ) {
    final host = response.requestOptions.uri.host;
    final receivedAt = DateTime.now();
    final headers = response.headers[HttpHeaders.setCookieHeader] ?? [];
    for (final header in headers) {
      // Some servers combine multiple cookies in one field. Expires may
      // contain a comma, but the date after it is not a cookie name.
      for (final field in header.split(_cookieSeparator)) {
        final Cookie cookie;
        try {
          cookie = Cookie.fromSetCookieValue('$field;');
        } on Exception {
          continue;
        }
        final domain = cookie.domain?.toLowerCase();
        final cookieDomain = domain != null && domain.startsWith('.')
            ? domain.substring(1)
            : domain;
        if (cookieDomain != null &&
            (!_cookieDomains.contains(cookieDomain) ||
                (host != cookieDomain && !host.endsWith('.$cookieDomain')))) {
          continue;
        }
        final maxAge = cookie.maxAge;
        if (maxAge != null) {
          cookie.expires = receivedAt.add(Duration(seconds: maxAge));
        }
        if (_isActive(cookie)) {
          cookies[cookie.name] = cookie;
        } else {
          cookies.remove(cookie.name);
        }
      }
    }
  }
}
