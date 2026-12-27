import 'dart:io';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void main() {
  const headers = {
    'referer': 'https://live.bilibili.com',
    'user-agent': 'test-player',
  };
  late HttpServer server;
  late String host;
  final requests = <Uri>[];

  setUp(() async {
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    host = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final response = request.response;
      final path = request.uri.path;
      requests.add(request.uri);
      try {
        if (path == '/403.flv' ||
            headers.entries
                .any((e) => request.headers.value(e.key) != e.value)) {
          response.statusCode = HttpStatus.forbidden;
        } else if (path == '/html.flv') {
          response.write('<html>denied</html>');
        } else if (path == '/live.m3u8') {
          response.write('#EXTM3U\n#EXTINF:1,\npart.ts\n');
        } else {
          response.write('F');
          await response.flush();
          response.write('LV');
          await response.flush();
          if (path == '/stall.flv') return;
          if (path == '/slow.flv') {
            await Future<void>.delayed(const Duration(milliseconds: 400));
          }
          if (path == '/near.flv') {
            await Future<void>.delayed(const Duration(milliseconds: 40));
          }
          response.add(List.filled(16 * 1024, 1));
          await response.flush();
          // Live responses stay open after the sample arrives.
          return;
        }
        await response.close();
      } on IOException {
        // Selection closes outstanding requests.
      }
    });
  });
  tearDown(() => server.close(force: true));

  test('rejects HTTP errors, HTML and header-only streams on the same host',
      () async {
    final index = await findFastestBilibiliLine([
      '$host/403.flv',
      '$host/html.flv',
      '$host/stall.flv',
      '$host/live.flv?sign=a%2Bb',
    ], headers: headers);
    expect(index, 3);
    expect(requests.lastWhere((uri) => uri.path == '/live.flv').query,
        'sign=a%2Bb');
  });

  test('ordinary CDN wins over a faster MCDN and a token is not a CDN',
      () async {
    expect(
        await findFastestBilibiliLine([
          '$host/live.flv?cdn=MCDN',
          '$host/slow.flv?token=mcdn',
        ], headers: headers),
        1);
  });

  test('MCDN can rescue failed primary lines within the time budget', () async {
    expect(
        await findFastestBilibiliLine([
          '$host/stall.flv',
          '$host/live.flv?cdn=mcdn',
        ], headers: headers, totalBudget: const Duration(milliseconds: 350)),
        1);
  });

  test('a small speed difference does not cause a reopen', () async {
    expect(
        await findFastestBilibiliLine([
          '$host/near.flv',
          '$host/live.flv',
        ], headers: headers),
        0);
  });

  test('a slow CDN loses even after sending the FLV header', () async {
    expect(
        await findFastestBilibiliLine([
          '$host/live.m3u8',
          '$host/slow.flv',
          '$host/live.flv',
          '$host/live.flv',
        ], headers: headers),
        2);
    expect(requests, hasLength(2));
  });

  test('prefers a real HLS playlist over a mislabeled stream', () async {
    expect(
        await findFastestBilibiliLine([
          '$host/wrong.m3u8',
          '$host/live.m3u8',
        ], headers: headers),
        1);
  });

  test('all probes failed keeps the initial line', () async {
    expect(
        await findFastestBilibiliLine([
          '$host/html.flv',
          '$host/403.flv',
        ], headers: headers),
        0);
  });

  test('failed probes free slots for later CDN candidates', () async {
    final index = await findFastestBilibiliLine([
      for (var i = 0; i < 5; i++) '$host/403.flv?id=$i',
      '$host/live.flv',
    ], headers: headers);
    expect(index, 5);
  });

  test('forcing HTTPS only rewrites the playback endpoint', () {
    const url = 'http://a.example/live.flv?source=http://b.example';
    expect(livePlaybackUrl(url, forceHttps: true),
        'https://a.example/live.flv?source=http://b.example');
    expect(livePlaybackUrl(url, forceHttps: false), url);
  });
}
