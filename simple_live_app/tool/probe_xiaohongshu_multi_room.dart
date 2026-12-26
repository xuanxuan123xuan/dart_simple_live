import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:simple_live_app/services/xiaohongshu_web_session_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// Anonymous desktop check. Supply one room and select a second from the
/// public directory, or supply two distinct room IDs to skip discovery.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  CoreLog.enableLog = false;
  // The Windows runner appends this when a normal app window already exists.
  final arguments =
      args.where((arg) => arg != '--simple-live-secondary-instance').toList();
  if (!XiaohongshuWebSessionService.usesNativeDesktopHost ||
      arguments.isEmpty ||
      arguments.length > 2 ||
      arguments.toSet().length != arguments.length ||
      arguments.any((id) => XiaohongshuSite.normalizeRoomId(id) != id)) {
    stderr.writeln('Expected one or two distinct numeric room IDs '
        '(received ${arguments.length} arguments).');
    exit(64);
  }
  final web = XiaohongshuWebSessionService(cookieProvider: () => '');
  final site = XiaohongshuSite(requestBridge: web)
    ..interactionBridge = Platform.isWindows ? web : null
    ..discoveryRequestBridge = web;
  final report = <String, Object>{'guest': true};
  final primary = _Channel(site);
  final secondary = _Channel(site);
  try {
    final second = arguments.length == 2
        ? arguments.last
        : await _selectCard(site, arguments.first, report);
    final rooms = await Future.wait([
      site.getRoomDetail(roomId: arguments.first),
      site.getRoomDetail(roomId: second),
    ]);
    report['status'] = rooms.map((r) => r.resolvedLiveStatus.name).toList();
    if (rooms.first.roomId != arguments.first ||
        rooms.last.roomId != second ||
        rooms.any((r) => r.resolvedLiveStatus != LiveStatusState.live)) {
      throw StateError('Both rooms must be live and match their cards.');
    }
    await Future.wait([primary.open(rooms.first), secondary.open(rooms.last)]);
    await Future.wait([primary.waitFor(4), secondary.waitFor(4)]);
    report['together'] = [primary.stats, secondary.stats];
    await secondary.receiver.stop();
    final before = primary.batches.length;
    final stopped = secondary.events;
    await primary.waitFor(before + 4);
    report['remaining'] = primary.stats;
    report['lateEvents'] = secondary.events - stopped;
  } catch (error) {
    report['failure'] = error is CoreError
        ? {'http': error.statusCode, 'kind': error.kind.name}
        : error.runtimeType.toString();
  } finally {
    await primary.receiver.stop();
    await secondary.receiver.stop();
    await web.discoverySession.close();
    web.onClose();
  }
  stdout.writeln(jsonEncode(report));
  await stdout.flush();
  exit(report.containsKey('failure') || report['lateEvents'] != 0 ? 1 : 0);
}

Future<String> _selectCard(
    XiaohongshuSite site, String exclude, Map<String, Object> report) async {
  final channels = <LiveSubCategory>[];
  try {
    final roots = await site.getCategores();
    channels.addAll(roots.expand((r) => r.children).where((c) => c.id != '0'));
    report['channels'] = channels.length;
  } on CoreError catch (error) {
    if (error.statusCode == 429) rethrow;
    report['categoryError'] = error.statusCode;
  }
  final cards = <LiveRoomItem>[];
  try {
    final first = await site.getRecommendRooms();
    cards.addAll(first.items.where((r) => r.roomId != exclude));
    final ids = first.items.map((r) => r.roomId).toSet();
    report['first'] = ids.length;
    if (first.hasMore) {
      final next = await site.getRecommendRooms(page: 2);
      report['second'] = next.items.length;
      report['duplicates'] =
          next.items.where((r) => ids.contains(r.roomId)).length;
    }
    report['refreshed'] = (await site.getRecommendRooms()).items.length;
  } on CoreError catch (error) {
    if (error.statusCode == 429 || (cards.isEmpty && channels.isEmpty)) rethrow;
    report['recommendError'] = error.statusCode;
  }
  if (cards.isEmpty && channels.isNotEmpty) {
    final category = await site.getCategoryRooms(channels.first);
    report['categoryRooms'] = category.items.length;
    cards.addAll(category.items.where((r) => r.roomId != exclude));
  }
  cards.sort((a, b) => b.online.compareTo(a.online));
  return cards.first.roomId;
}

class _Channel {
  _Channel(XiaohongshuSite site) : receiver = site.getDanmaku();
  final LiveDanmaku receiver;
  final batches = <int>[];
  int chats = 0;
  int viewers = 0;
  int get events => chats + viewers;
  bool closed = false;
  final _progress = StreamController<int>.broadcast();

  Map<String, Object> get stats => {
        'batches': batches.toList(),
        'chats': chats,
        'viewers': viewers,
      };

  Future<void> open(LiveRoomDetail detail) async {
    final args = detail.danmakuData as XiaohongshuDanmakuArgs;
    receiver.onMessage = (msg) {
      if (msg.type == LiveMessageType.chat) chats++;
      if (msg.type == LiveMessageType.online) viewers++;
    };
    receiver.onClose = (_) {
      closed = true;
      _progress.close();
    };
    await receiver.start(XiaohongshuDanmakuArgs(
      roomId: detail.roomId,
      onStop: args.onStop,
      fetchPage: (cursor) async {
        final page = await args.fetchPage(cursor);
        batches.add(page.comments.length);
        Timer.run(() {
          if (!closed) _progress.add(batches.length);
        });
        return page;
      },
    ));
  }

  Future<void> waitFor(int count) async {
    if (closed) throw StateError('Channel closed');
    if (batches.length >= count) return;
    await _progress.stream
        .firstWhere((n) => n >= count)
        .timeout(const Duration(minutes: 2));
  }
}
