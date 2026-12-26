import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tvos_app/live_page.dart';
import 'package:simple_live_tvos_app/playback_sources.dart';
import 'package:simple_live_tvos_app/room_library.dart';
import 'package:simple_live_tvos_app/site_registry.dart';
import 'package:simple_live_tvos_app/tvos_playback.dart';
import 'package:simple_live_tvos_app/xiaohongshu_link.dart';

const host = '0123456789abcdef01234567';
const oldRoom = RoomRef(
    provider: LiveProvider.xiaohongshu,
    roomId: '12345678',
    title: 'A',
    xiaohongshuHostId: host);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await RoomLibrary.instance.initialize();
  });

  test('direct room and trusted short shares preserve only the host hint',
      () async {
    const link =
        'https://www.xiaohongshu.com/livestream/12345678?host_id=$host&extra=discard';
    expect((await parseXiaohongshuRoom('12345678'))!.roomId, oldRoom.roomId);
    final parsed = await parseXiaohongshuRoom('分享 https://xhslink.com/abc，点击查看',
        redirect: (_) async => Uri.parse(link));
    expect(parsed!.roomId, oldRoom.roomId);
    expect(parsed.xiaohongshuHostId, host);
    expect(parsed.toJson().toString(), isNot(contains('discard')));
    expect(await parseXiaohongshuRoom('$link&host_id=$host'), isNull);
    expect(
        await parseXiaohongshuRoom('https://xhslink.com/abc',
            redirect: (_) async => Uri.parse(
                'https://www.xiaohongshu.com.example/livestream/12345678')),
        isNull);
    expect(
        await parseXiaohongshuRoom(
            'https://www.xiaohongshu.com/explore/12345678'),
        isNull);
  });

  test(
      'verified live host moves a local favorite once, omitting FLV-only quality',
      () async {
    final library = RoomLibrary.instance;
    await library.toggleFavorite(oldRoom);
    final site = _Site();
    final next = await resolveRoom(oldRoom, provider: site);
    expect(site.requestedHost, host);
    expect(next.qualities.map((q) => q.quality), ['高清']);
    await library.visited(next.reference);
    await library.initialize();
    expect(library.favorites.single.roomId, '87654321');
    expect(library.favorites.single.xiaohongshuHostId, host);
    expect(library.isFavorite(oldRoom), isTrue);
    await library.toggleFavorite(next.reference);
    expect(library.favorites, isEmpty);
  });

  test('conflicting or inconclusive snapshots cannot move the old favorite',
      () async {
    final library = RoomLibrary.instance;
    await library.toggleFavorite(oldRoom);
    for (final site in [
      _Site()..returnedHost = 'aaaaaaaaaaaaaaaaaaaaaaaa',
      _Site()..status = LiveStatusState.unknown,
      _Site()..status = LiveStatusState.offline,
    ]) {
      await expectLater(
          resolveRoom(oldRoom, provider: site),
          throwsA(isA<RoomUnavailable>().having(
              (e) => e.message,
              'reason',
              contains(
                  site.status == LiveStatusState.offline ? '未开播' : '暂无法确认'))));
      expect(library.favorites.single.key, oldRoom.key);
    }
  });

  testWidgets(
      'reconnecting comments preserves media and rejects stale callbacks',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final site = _Site();
    final playback = _Playback();
    await tester.pumpWidget(MaterialApp(
        home:
            LivePage(reference: oldRoom, provider: site, playback: playback)));
    await tester.pump();
    await tester.pump();
    final first = site.receivers.single;
    final lateClose = first.onClose!;
    final lateMessage = first.onMessage!;
    lateClose('小红书评论访问受限');
    await tester.pump();
    expect(find.text('小红书评论访问受限'), findsOneWidget);
    await tester.tap(find.text('重连弹幕'));
    await tester.pump();
    expect(first.stopped, isTrue);
    expect(site.receivers, hasLength(2));
    expect(playback.opens, 1);
    lateClose('已退出');
    lateMessage(_message('old'));
    site.receivers.last.onMessage!(_message('new'));
    await tester.pump();
    expect(find.text('已退出'), findsNothing);
    expect(find.text('fixture: old'), findsNothing);
    expect(find.text('fixture: new'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(site.receivers.last.stopped, isTrue);
    expect(site.receivers.last.onMessage, isNull);
  });
}

LiveMessage _message(String value) => LiveMessage(
    type: LiveMessageType.chat,
    userName: 'fixture',
    message: value,
    color: LiveMessageColor.white);

class _Site extends XiaohongshuSite {
  String? requestedHost;
  String returnedHost = host;
  LiveStatusState status = LiveStatusState.live;
  final receivers = <_Receiver>[];

  @override
  LiveDanmaku getDanmaku() {
    final receiver = _Receiver();
    receivers.add(receiver);
    return receiver;
  }

  @override
  Future<LiveRoomDetail> getRoomDetail(
      {required String roomId, String? hostId}) async {
    requestedHost = hostId;
    final live = status == LiveStatusState.live;
    final snapshot = XiaohongshuRoomSnapshot(
        roomId: '87654321',
        hostId: returnedHost,
        title: 'B',
        cover: '',
        userName: '',
        userAvatar: '',
        online: 1,
        live: live,
        liveStatus: '',
        roomStatus: 1,
        streams: [
          XiaohongshuStreamVariant(
              url: 'https://example.com/source.flv', quality: '原画'),
          XiaohongshuStreamVariant(
              url: 'https://example.com/play.m3u8', quality: '高清'),
        ],
        url: '');
    return LiveRoomDetail(
        roomId: snapshot.roomId,
        title: 'B',
        cover: '',
        userName: '',
        userAvatar: '',
        online: 1,
        status: live,
        url: '',
        data: snapshot,
        liveStatusState: status,
        danmakuData: 1);
  }
}

class _Receiver extends LiveDanmaku {
  bool stopped = false;
  @override
  Future<void> stop() async {
    stopped = true;
  }
}

class _Playback implements TvosPlaybackBackend {
  int opens = 0;
  @override
  Future<TvosPlaybackSession> open(String url,
      {Map<String, String> headers = const {},
      Duration timeout = Duration.zero}) async {
    opens++;
    throw StateError('fixture');
  }

  @override
  Future<void> close() async {}
}
