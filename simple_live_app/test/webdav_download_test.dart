import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/webdav_client.dart';

void main() {
  test('WebDAV retains XML for listings only and supports redirected GET', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <HttpRequest>[];
    final bytes = Uint8List.fromList([0, 1, 128, 255]);
    var redirect = false;
    server.listen((request) async {
      requests.add(request);
      final response = request.response;
      await request.drain<void>();
      if (request.method == 'MKCOL' || request.method == 'PUT') {
        response.statusCode = 201;
      } else if (request.method == 'PROPFIND') {
        response.statusCode = 207;
        response.write('<d:multistatus xmlns:d="DAV:"/>');
      } else if (request.method == 'GET') {
        if (redirect && request.uri.path != '/download') {
          await response.redirect(Uri.parse('/download'), status: 302);
          return;
        }
        response.add(bytes);
      }
      await response.close();
    });
    final dav = DAVClient('http://127.0.0.1:${server.port}', 'test', 'test');
    expect(await dav.pingCompleter.future, isTrue);
    await dav.client.readDir('/');
    await dav.backup(bytes);
    expect(await dav.recovery(), bytes);
    redirect = true;
    expect(await dav.recovery(), bytes);
    final listing = requests.singleWhere((r) => r.method == 'PROPFIND');
    expect(listing.headers.contentType?.mimeType, 'application/xml');
    expect(requests.any((r) => r.method == 'PUT'), isTrue);
    final gets = requests.where((r) => r.method == 'GET');
    expect(gets.length, 3);
    expect(gets.last.uri.path, '/download');
    for (final request in gets) {
      expect(request.headers.contentType, isNull);
    }
  });
}
