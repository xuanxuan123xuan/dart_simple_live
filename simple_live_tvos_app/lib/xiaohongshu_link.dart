import 'dart:io' show HttpClient, HttpHeaders;
import 'package:simple_live_core/simple_live_core.dart';
import 'site_registry.dart';

/// Resolve only public share redirects. No account cookies or media headers.
Future<RoomRef?> parseXiaohongshuRoom(
  String input, {
  Future<Uri?> Function(Uri)? redirect,
}) async {
  var id = XiaohongshuSite.normalizeRoomId(input);
  String? hostId;
  if (id == null) {
    final url = RegExp(r'https?://[^\s，。！；、）】]+').firstMatch(input)?.group(0);
    if (url == null) return null;
    var uri = Uri.tryParse(url);
    for (var hop = 0; hop <= 5; hop++) {
      if (uri == null ||
          uri.userInfo.isNotEmpty ||
          !{'http', 'https'}.contains(uri.scheme) ||
          uri.port != (uri.scheme == 'https' ? 443 : 80)) {
        return null;
      }
      if ({'xhslink.com', 'www.xhslink.com'}.contains(uri.host)) {
        if (hop == 5) return null;
        uri = await (redirect ?? _redirect)(uri.replace(scheme: 'https'));
        continue;
      }
      if (!{
        'xiaohongshu.com',
        'www.xiaohongshu.com',
        'live-room.xiaohongshu.com'
      }.contains(uri.host)) {
        return null;
      }
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      final room = switch (segments) {
        ['livestream', final value] || ['livestream', _, final value] => value,
        ['hina', 'livestream', final value, final suffix]
            when RegExp(r'^\d+$').hasMatch(suffix) =>
          value,
        _ => '',
      };
      id = XiaohongshuSite.normalizeRoomId(room);
      final hints = uri.queryParametersAll['host_id'];
      if (hints != null) {
        hostId =
            hints.length == 1 ? RoomRef.normalizeHostId(hints.single) : null;
        if (hostId == null) return null;
      }
      break;
    }
  }
  if (id == null) return null;
  return RoomRef(
      provider: LiveProvider.xiaohongshu,
      roomId: id,
      title: '房间 $id',
      xiaohongshuHostId: hostId);
}

Future<Uri?> _redirect(Uri uri) async {
  const timeout = Duration(seconds: 5);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.followRedirects = false;
    final response = await request.close().timeout(timeout);
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (!response.isRedirect || location == null) return null;
    return uri.resolve(location);
  } finally {
    client.close(force: true);
  }
}
