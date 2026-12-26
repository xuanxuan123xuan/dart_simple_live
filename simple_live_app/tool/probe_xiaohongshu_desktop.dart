import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:simple_live_app/services/xiaohongshu_web_session_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// A separate Flutter entry point for an isolated, anonymous desktop smoke test.
/// No application storage, user browser profile or account service is opened.
Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  CoreLog.enableLog = false;
  final roomId = arguments.isEmpty
      ? null
      : XiaohongshuSite.normalizeRoomId(arguments.first);
  if (roomId == null || !Platform.isWindows) {
    stderr.writeln('Expected a numeric room ID on Windows.');
    exit(64);
  }
  final web = XiaohongshuWebSessionService(cookieProvider: () => '');
  final site = XiaohongshuSite(requestBridge: web, interactionBridge: web)
    ..discoveryRequestBridge = web;
  final report = <String, Object>{'guest': true};
  try {
    await Future.wait([
      _measure(report, 'room', () => _room(site, roomId)),
      _measure(report, 'recommend', () => _feed(site)),
      _measure(report, 'categories', () => _categories(site)),
    ]);
  } finally {
    await web.discoverySession.close();
    await web.releaseRoom(roomId);
    web.onClose();
  }
  stdout.writeln(jsonEncode(report));
  await stdout.flush();
  exit(0);
}

Future<void> _measure(Map<String, Object> report, String task,
    Future<Map<String, Object>> Function() run) async {
  try {
    report[task] = await run();
  } on CoreError catch (error) {
    report[task] = {'http': error.statusCode, 'kind': error.kind.name};
  } catch (error) {
    report[task] = {'error': error.runtimeType.toString()};
  }
}

Future<Map<String, Object>> _feed(XiaohongshuSite site) async {
  final first = await site.getRecommendRooms();
  final ids = first.items.map((room) => room.roomId).toSet();
  final result = <String, Object>{'first': ids.length};
  if (first.hasMore) {
    final next = await site.getRecommendRooms(page: 2);
    result['second'] = next.items.length;
    result['duplicates'] =
        next.items.where((room) => ids.contains(room.roomId)).length;
  }
  result['refreshed'] = (await site.getRecommendRooms()).items.length;
  return result;
}

Future<Map<String, Object>> _categories(XiaohongshuSite site) async {
  final roots = await site.getCategores();
  final channels =
      roots.expand((root) => root.children).where((c) => c.id != '0');
  final counts = <int>[];
  for (final channel in channels.take(2)) {
    counts.add((await site.getCategoryRooms(channel)).items.length);
  }
  return {'available': channels.length, 'rooms': counts};
}

Future<Map<String, Object>> _room(XiaohongshuSite site, String roomId) async {
  final room = await site.getRoomDetail(roomId: roomId);
  final result = <String, Object>{
    'status': room.resolvedLiveStatus.name,
    'sameRoom': room.roomId == roomId,
  };
  if (room.resolvedLiveStatus != LiveStatusState.live) return result;
  final args = room.danmakuData as XiaohongshuDanmakuArgs;
  final receiver = site.getDanmaku();
  final done = Completer<void>();
  final batches = <Map<String, Object>>[];
  final failures = <Map<String, Object>>[];
  result['attemptErrors'] = failures;
  result['batches'] = batches;
  var chats = 0;
  var viewers = 0;
  receiver.onMessage = (message) {
    if (message.type == LiveMessageType.chat) chats++;
    if (message.type == LiveMessageType.online) viewers++;
  };
  receiver.onClose = (_) {
    result['closed'] = true;
    if (!done.isCompleted) done.complete();
  };
  result['source'] = 'webview2-visible-chat';
  result['serverTimestampsAvailable'] = false;
  try {
    await receiver.start(XiaohongshuDanmakuArgs(
      roomId: room.roomId,
      onStop: args.onStop,
      fetchPage: (cursor) async {
        final before = chats;
        late final XiaohongshuInteractionPage page;
        try {
          page = await args.fetchPage(cursor);
        } on CoreError catch (error) {
          failures.add({'status': error.statusCode, 'kind': error.kind.name});
          rethrow;
        }
        final batch = <String, Object>{
          'count': page.comments.length,
          if (page.hasViewerCount) 'viewers': page.viewerCount,
          'intervalMs': page.nextRequestInterval.inMilliseconds,
        };
        batches.add(batch);
        Timer.run(() {
          batch['events'] = chats - before;
          if ((batches.length >= 20 ||
                  (batches.length >= 4 && chats > 0 && chats > before)) &&
              !done.isCompleted) {
            done.complete();
          }
        });
        return page;
      },
    ));
    await done.future.timeout(const Duration(minutes: 5));
    result['viewerUpdates'] = viewers;
  } finally {
    await receiver.stop();
  }
  return result;
}
