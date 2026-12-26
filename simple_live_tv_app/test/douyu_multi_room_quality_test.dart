import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_tv_app/modules/live_room/player/tv_danmaku_content.dart';
import 'package:simple_live_tv_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_tv_app/modules/multi_room/multi_room_controller.dart';
import 'package:simple_live_tv_app/modules/live_room/player/tv_playback_intent.dart';
import 'package:simple_live_tv_app/modules/multi_room/multi_room_player_controller.dart';
import 'package:simple_live_tv_app/services/xiaohongshu_account_service.dart';

class _WindowsAccount extends XiaohongshuAccountService {
  @override
  bool get usesDesktopChat => true;

  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Settings extends AppSettingsController {
  @override
  // No local-storage initialization is needed for controller tests.
  // ignore: must_call_super
  void onInit() {}
  @override
  void setDanmuEnable(bool e) => danmuEnable.value = e;
}

class _Streams implements PlayerStream {
  final errors = StreamController<String>.broadcast();
  final completions = StreamController<bool>.broadcast();

  @override
  Stream<String> get error => errors.stream;
  @override
  Stream<bool> get completed => completions.stream;
  @override
  Stream<PlayerLog> get log => const Stream<PlayerLog>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Player implements Player {
  @override
  final _Streams stream = _Streams();
  final opened = <String>[];
  final openPlayModes = <bool>[];
  int playCalls = 0;
  int pauseCalls = 0;
  final volumes = <double>[];
  Completer<void>? openGate;
  bool emitPreviousEventsOnOpen = false;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    opened.add((playable as Media).uri);
    openPlayModes.add(play);
    await openGate?.future;
    if (emitPreviousEventsOnOpen) {
      stream.errors.add('late previous-source error');
      stream.completions.add(true);
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> play() async {
    playCalls++;
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
  }

  @override
  Future<void> dispose() async {
    await stream.errors.close();
    await stream.completions.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Danmaku extends LiveDanmaku {
  int starts = 0;
  int stops = 0;
  Completer<void>? pending;

  @override
  Future<void> start(dynamic args) async {
    starts++;
    await pending?.future;
  }

  @override
  Future<void> stop() async => stops++;
}

class _Site extends LiveSite {
  int calls = 0;
  bool failDanmaku = false;
  bool hasLowQuality = false;
  final danmaku = _Danmaku();

  @override
  LiveDanmaku getDanmaku() {
    if (failDanmaku) throw StateError('signing failed');
    return danmaku;
  }

  Completer<LivePlayUrl>? gate;
  final requestedRates = <int>[];

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async =>
      LiveRoomDetail(
          roomId: roomId,
          title: 'test',
          cover: '',
          userName: '',
          userAvatar: '',
          online: 1,
          status: true,
          url: '');

  @override
  Future<List<LivePlayQuality>> getPlayQualites(
          {required LiveRoomDetail detail}) async =>
      [
        LivePlayQuality(quality: '原画', data: 0),
        if (hasLowQuality) LivePlayQuality(quality: '流畅', data: 1)
      ];

  LivePlayUrl urls(String name) => LivePlayUrl(
        urls: [
          'https://example.test/$calls/one',
          'https://example.test/$calls/two'
        ],
        actualQuality: LivePlayQuality(quality: name, data: null),
      );

  @override
  Future<LivePlayUrl> getPlayUrls(
      {required LiveRoomDetail detail,
      required LivePlayQuality quality}) async {
    calls++;
    requestedRates.add(quality.data as int);
    return gate == null ? urls('蓝光4M') : await gate!.future;
  }
}

class _Controller extends MultiRoomPlayerController {
  _Controller(super.item, this._testPlayer);
  final _Player _testPlayer;
  @override
  _Player get player => _testPlayer;
}

void main() {
  late _Site site;
  late _Player player;
  late _Controller controller;

  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
    site = _Site();
    player = _Player();
    controller = _Controller(
      MultiRoomItem(
          site:
              Site(id: 'douyu', name: '斗鱼', logo: '', liveSite: site, index: 0),
          roomId: '1',
          userName: 'test',
          face: ''),
      player,
    );
  });

  tearDown(() async {
    await controller.closePlaybackSession();
    Get.reset();
  });

  Site xhs() =>
      Site(id: 'xiaohongshu', name: '小红书', logo: '', liveSite: site, index: 0);

  test('Windows XHS account changes preserve video and disabled comments',
      () async {
    final account = Get.put<XiaohongshuAccountService>(_WindowsAccount());
    controller = _Controller(
        MultiRoomItem(
            site: xhs(), roomId: '12345678', userName: 'test', face: ''),
        player);
    controller.startWatchingAccountChanges();
    await controller.setDanmakuActive(true);
    await controller.load();
    await Future<void>.delayed(Duration.zero);
    expect(site.danmaku.starts, 1);
    account.cookieRevision.value++;
    await Future<void>.delayed(Duration.zero);
    expect(site.danmaku.starts, 2);
    await controller.setDanmakuActive(false);
    account.cookieRevision.value++;
    await Future<void>.delayed(Duration.zero);
    expect(site.danmaku.starts, 2);
    expect(player.opened, hasLength(1));
  });

  test('XHS multi-room quality, line and comment retries stay independent',
      () async {
    site.hasLowQuality = true;
    site.danmaku.pending = Completer<void>();
    controller = _Controller(
        MultiRoomItem(
            site: xhs(), roomId: '12345678', userName: 'test', face: ''),
        player);
    await controller.setDanmakuActive(true);
    await controller.load();
    await Future<void>.delayed(Duration.zero);
    expect(site.danmaku.starts, 1);
    await controller.selectQuality(1 - controller.qualityIndex);
    await controller.selectLine(1);
    expect(site.danmaku.starts, 1);
    expect(player.opened, hasLength(3));
    final staleReady = site.danmaku.onReady!;
    site.danmaku.onClose!('等待服务恢复');
    expect(controller.danmakuStatus.value, '等待服务恢复');
    await controller.reconnectDanmaku().timeout(const Duration(seconds: 1));
    expect(site.danmaku.starts, 2);
    staleReady();
    expect(controller.danmakuStatus.value, '弹幕连接中');
    site.danmaku.onReady!();
    expect(controller.danmakuStatus.value, isEmpty);
    expect(player.opened, hasLength(3));
    await controller
        .setDanmakuActive(false)
        .timeout(const Duration(seconds: 1));
    expect(site.danmaku.stops, 2);
    expect(site.danmaku.onMessage, isNull);
    site.danmaku.pending!.complete();
  });

  test('XHS single-room ignores late callbacks after toggle or reconnect',
      () async {
    final room = LiveRoomController(pSite: xhs(), pRoomId: '12345678');
    room.detail.value = await site.getRoomDetail(roomId: room.roomId);
    room.liveStatus.value = true;
    room.showDanmakuState.value = true;
    await room.reconnectDanmaku();
    final staleClose = site.danmaku.onClose!;
    staleClose('请求受限');
    expect(room.danmakuStatus.value, '请求受限');
    await room.reconnectDanmaku();
    site.danmaku.onReady!();
    staleClose('旧连接已关闭');
    expect(room.danmakuStatus.value, isEmpty);
    final lateClose = site.danmaku.onClose!;
    room.setDanmakuVisible(false);
    lateClose('忽略迟到事件');
    await room.reconnectDanmaku();
    expect(site.danmaku.starts, 2);
    expect(room.danmakuStatus.value, isEmpty);
    expect(site.calls, 0);
    room.focusNode.dispose();
  });

  test('TV screen filters ignore invalid patterns and block matches', () {
    expect(isTvDanmakuBlocked('测试123', ['/[/', '/测试[0-9]/']), isTrue);
    expect(isTvDanmakuBlocked('测试', ['测试']), isTrue);
    expect(isTvDanmakuBlocked('测试', ['/[/', '不同']), isFalse);
  });

  test('multi-room keeps original request while showing fallback and recovery',
      () async {
    await controller.load();
    expect(controller.qualityInfo.value, '蓝光4M');
    expect(controller.requestedQualityInfo.value, '原画');
    expect(controller.qualityDisplayInfo, contains('实际 蓝光4M'));
    site.gate = Completer<LivePlayUrl>();
    final refresh = controller.load();
    await Future<void>.delayed(Duration.zero);
    expect(controller.qualityInfo.value, '蓝光4M');
    site.gate!.complete(site.urls('原画'));
    await refresh;
    expect(controller.qualityInfo.value, '原画');
    expect(site.requestedRates, [0, 0]);
  });

  test('events queued by previous media during reopen cannot switch new lines',
      () async {
    await controller.load();
    player.emitPreviousEventsOnOpen = true;
    await controller.load();
    await Future<void>.delayed(Duration.zero);
    expect(player.opened, hasLength(2));
    expect(controller.lineInfo.value, '线路 1/2');
    expect(controller.errorText.value, isEmpty);
  });

  test('an older load cannot replace the active actual quality or URLs',
      () async {
    site.gate = Completer<LivePlayUrl>();
    final pending = site.gate!;
    final oldLoad = controller.load();
    while (site.calls == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    site.gate = null;
    await controller.load();
    pending.complete(site.urls('stale quality'));
    await oldLoad;
    expect(controller.qualityInfo.value, '蓝光4M');
    expect(player.opened, hasLength(1));
  });

  test('a pause during native open is not undone when open completes late',
      () async {
    player.openGate = Completer<void>();
    final loading = controller.load();
    while (player.opened.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }

    final pause = controller.setUserPaused(true);
    player.openGate!.complete();
    await Future.wait([loading, pause]);

    expect(player.openPlayModes, [false]);
    expect(player.playCalls, 0);
    expect(player.pauseCalls, greaterThan(0));
    expect(controller.userPaused.value, isTrue);
  });
  test('scheduled account reload immediately rejects old account result',
      () async {
    site.gate = Completer<LivePlayUrl>();
    final oldLoad = controller.load();
    while (site.calls == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    controller.markLoadScheduled();
    site.gate!.complete(site.urls('old account'));
    await oldLoad;
    expect(player.opened, isEmpty);
    expect(controller.qualityInfo.value, isEmpty);
    site.gate = null;
    await controller.load();
    expect(player.opened, hasLength(1));
  });

  test('danmaku construction failure leaves playable video intact', () async {
    site.failDanmaku = true;
    await controller.setDanmakuActive(true);
    await controller.load();
    await Future<void>.delayed(Duration.zero);
    expect(site.calls, 1);
    expect(player.playCalls, 1);
    expect(controller.liveStatus.value, isTrue);
    expect(controller.errorText.value, isEmpty);
  });

  test(
      'unchanged danmaku preference keeps its connection and reload reconnects',
      () async {
    await controller.setDanmakuActive(true);
    await controller.load();
    await Future<void>.delayed(Duration.zero);
    expect(site.danmaku.starts, 1);
    final stopsAfterLoad = site.danmaku.stops;
    await controller.setDanmakuActive(true);
    await controller.setDanmakuActive(true);
    expect(site.danmaku.starts, 1);
    expect(site.danmaku.stops, stopsAfterLoad);

    await controller.load();
    await Future<void>.delayed(Duration.zero);
    expect(site.danmaku.starts, 2);
    await controller.setDanmakuActive(false);
    expect(controller.showDanmakuState.value, isFalse);
    final stopsAfterDisable = site.danmaku.stops;
    await controller.setDanmakuActive(false);
    expect(site.danmaku.stops, stopsAfterDisable);
    await controller.setDanmakuActive(true);
    expect(site.danmaku.starts, 3);
    expect(controller.showDanmakuState.value, isTrue);
  });

  test('resume after pause during open binds recovery to resumed media',
      () async {
    player.openGate = Completer<void>();
    final loading = controller.load();
    while (player.opened.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    final pause = controller.setUserPaused(true);
    player.openGate!.complete();
    await Future.wait([loading, pause]);
    await controller.setUserPaused(false);
    expect(player.playCalls, 1);
    player.stream.completions.add(true);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(player.opened, hasLength(3));
  });

  test('background resume rebinds completion recovery', () async {
    await controller.load();
    controller.suspend(TvPlaybackSuspension.background);
    controller.resume(TvPlaybackSuspension.background);
    await Future<void>.delayed(Duration.zero);
    player.stream.completions.add(true);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(player.opened, hasLength(3));
  });

  test('memory release rejects URL response still in flight', () async {
    site.gate = Completer<LivePlayUrl>();
    final loading = controller.load();
    while (site.calls == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await controller.releaseForMemoryPressure();
    site.gate!.complete(site.urls('released'));
    await loading;
    expect(controller.isReleasedForMemory, isTrue);
    expect(player.opened, isEmpty);
    expect(player.playCalls, 0);
  });

  test('rapid audio selection and secondary volume keep one audible source',
      () async {
    final otherPlayer = _Player();
    final other = _Controller(
        MultiRoomItem(
          site: controller.item.site,
          roomId: '2',
          userName: 'other',
          face: '',
        ),
        otherPlayer);
    final parent = MultiRoomController([]);
    parent.sessions
        .addAll({controller.item.key: controller, other.item.key: other});
    parent.rooms.addAll([controller.item, other.item]);
    parent.mainRoomKey.value = controller.item.key;
    await Future.wait([
      parent.setAudioEnabled(controller.item.key, true),
      parent.setAudioEnabled(other.item.key, true),
      parent.changeRoomVolume(controller.item, 8),
    ]);
    expect(parent.audioRoomKeys, {controller.item.key});
    expect(controller.muted.value, isFalse);
    expect(other.muted.value, isTrue);
    expect(otherPlayer.volumes.last, 0);
    expect(player.volumes.last, 80);
    await other.closePlaybackSession();
  });
}
