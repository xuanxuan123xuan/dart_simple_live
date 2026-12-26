import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, exitCode;
import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// Read-only live probe; prints no cookies, signatures or media URLs.
Future<void> main(List<String> args) async {
  CoreLog.enableLog = false;
  final authenticated = args.length == 2 && args.last == '--with-cookie';
  if ((args.length != 1 && !authenticated) ||
      XiaohongshuSite.normalizeRoomId(args.first) == null) {
    print('Usage: probe_xiaohongshu.dart ROOM_ID [--with-cookie]');
    exitCode = 64;
    return;
  }
  final site = XiaohongshuSite();
  if (authenticated) {
    site.cookie = XiaohongshuSite.normalizeCookie(
        Platform.environment['XHS_PROBE_COOKIE'] ?? '');
    if (site.cookie.isEmpty) {
      print('Missing or invalid XHS_PROBE_COOKIE');
      exitCode = 64;
      return;
    }
  }
  final result = <String, dynamic>{
    'session': authenticated ? 'cookie supplied' : 'guest',
  };
  try {
    await probe(site, args.first, result);
  } catch (error) {
    result['failure'] = error is CoreError
        ? {'http': error.statusCode, 'kind': error.kind.name}
        : error.runtimeType.toString();
    exitCode = 1;
  }
  print(jsonEncode(result));
}

Future<void> probe(
    XiaohongshuSite site, String roomId, Map<String, dynamic> result) async {
  final room = await site.getRoomDetail(roomId: roomId);
  final qualities = await site.getPlayQualites(detail: room);
  result.addAll({
    'status': room.resolvedLiveStatus.name,
    'titlePresent': room.title.isNotEmpty,
    'anchorPresent': room.userName.isNotEmpty,
    'coverPresent': room.cover.isNotEmpty,
    'viewerCount': room.online,
    'aspectRatio': XiaohongshuSite.resolveStreamAspectRatio(room.data),
    'qualityCount': qualities.length,
  });
  if (room.resolvedLiveStatus == LiveStatusState.live && qualities.isNotEmpty) {
    final urls = await site.getPlayUrls(detail: room, quality: qualities.first);
    result['lineCount'] = urls.urls.length;
    final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10)));
    for (final protocol in ['m3u8', 'flv']) {
      final candidates =
          urls.urls.where((url) => Uri.parse(url).path.endsWith('.$protocol'));
      if (candidates.isEmpty) continue;
      try {
        if (protocol == 'm3u8') {
          final response = await dio.get<String>(candidates.first,
              options: Options(
                  headers: urls.headers, responseType: ResponseType.plain));
          result['hls'] = {
            'http': response.statusCode,
            'playlist': response.data?.startsWith('#EXTM3U') == true
          };
        } else {
          final response = await dio.get<ResponseBody>(candidates.first,
              options: Options(
                  headers: {...?urls.headers, 'Range': 'bytes=0-15'},
                  responseType: ResponseType.stream));
          final prefix = <int>[];
          await for (final chunk in response.data!.stream) {
            prefix.addAll(chunk.take(3 - prefix.length));
            if (prefix.length >= 3) break;
          }
          result['flv'] = {
            'http': response.statusCode,
            'header': ascii.decode(prefix, allowInvalid: true) == 'FLV'
          };
        }
      } on DioException catch (error) {
        result[protocol] = {
          'http': error.response?.statusCode,
          'error': error.type.name
        };
      }
    }
    dio.close(force: true);
  }
  final batches = <Map<String, dynamic>>[];
  result['interaction'] = batches;
  final args = room.danmakuData as XiaohongshuDanmakuArgs;
  final receiver = site.getDanmaku();
  final done = Completer<void>();
  final joined = DateTime.now().millisecondsSinceEpoch;
  receiver.onMessage = (message) {
    if (message.type == LiveMessageType.chat) {
      batches.last['events']++;
    }
  };
  receiver.onClose = (message) {
    result['closed'] = message;
    if (!done.isCompleted) done.complete();
  };
  try {
    await receiver.start(XiaohongshuDanmakuArgs(
      roomId: room.roomId,
      onStop: args.onStop,
      fetchPage: (cursor) async {
        final page = await args.fetchPage(cursor);
        batches.add({
          'count': page.comments.length,
          'full': page.comments.length >= 10,
          'cursorAdvanced': page.endTimestamp > cursor,
          'nextMs': page.nextRequestInterval.inMilliseconds,
          'events': 0,
          'timestampAfterJoin': page.comments.where((comment) {
            final stamp = int.tryParse(comment.timestamp) ?? 0;
            final ms = stamp < 10000000000 ? stamp * 1000 : stamp;
            return ms > joined && ms <= DateTime.now().millisecondsSinceEpoch;
          }).length,
        });
        if (batches.length == 4) {
          // Allow the receiver to consume the last page before stopping.
          Timer.run(() {
            if (!done.isCompleted) done.complete();
          });
        }
        return page;
      },
    ));
    await done.future.timeout(const Duration(minutes: 5));
  } finally {
    await receiver.stop();
  }
}
