import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/services/live_link_health_models.dart';
import 'package:simple_live_app/services/live_play_quality_presentation.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Player extends LiveRoomController {
  _Player()
      : super(
            pSite: Sites.allSites[Constant.kXiaohongshu]!, pRoomId: '12345678');

  final attempts = <int>[];
  final messagesShown = <String>[];
  int opens = 0;
  int saves = 0;

  @override
  void saveQualityMemory({bool saveLine = false}) => saves++;

  @override
  void addSysMsg(String msg) => messagesShown.add(msg);

  @override
  Future<void> initPlaylist({
    required int requestRevision,
    bool allowOhosAutoLineSelection = true,
    bool ohosPlaybackRecovery = false,
  }) async {
    opens++;
    throw StateError('media unavailable');
  }

  @override
  Future<bool> setPlayer({
    bool refreshUrls = false,
    bool rotateOhosLine = false,
    bool suppressOhosAutoLineSelection = false,
    LiveReconnectReason? reconnectReason,
    bool? reconnectHostChanged,
  }) async {
    attempts.add(currentLineIndex);
    return currentLineIndex == 0;
  }
}

void main() {
  late _Player controller;
  const sources = ['https://a.example/1.flv', 'https://b.example/1.m3u8'];
  setUp(() {
    Get.put<AppSettingsController>(_Settings());
    controller = _Player()
      ..currentLineIndex = 0
      ..playUrls.assignAll(sources)
      ..playHeaders = {'Referer': 'room'}
      ..currentQuality = 1
      ..qualites.assignAll([
        LivePlayQuality(quality: 'HD', data: null),
        LivePlayQuality(quality: 'SD', data: null),
      ])
      ..qualityPresentation.value = LivePlayQualityPresentation(
        requestedQuality: 'HD',
        actualQuality: null,
      );
  });
  tearDown(Get.reset);

  test('manual comment retry uses the current room without reopening media',
      () async {
    var requests = 0;
    controller.liveStatus.value = true;
    controller.detail.value = LiveRoomDetail(
      roomId: controller.roomId,
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: true,
      url: '',
      danmakuData: XiaohongshuDanmakuArgs(
        roomId: controller.roomId,
        fetchPage: (cursor) async {
          requests++;
          return XiaohongshuInteractionPage.fromResponse({'comments': []});
        },
      ),
    );
    controller.onWSClose('评论连接已断开');
    expect(controller.canReconnectComments.value, isTrue);
    await Future.wait([
      controller.reconnectComments(),
      controller.reconnectComments(),
    ]);
    await controller.liveDanmaku.stop();
    expect(requests, 1);
    expect(controller.canReconnectComments.value, isFalse);
    expect(controller.opens, 0);
    expect(controller.attempts, isEmpty);
    expect(controller.playUrls, sources);
  });

  test(
      'failed manual switch reopens the original line without saving the bad line',
      () async {
    await controller.changePlayLine(1);
    expect(controller.attempts, [1, 0]);
    expect(controller.currentLineIndex, 0);
    expect(controller.saves, 0);
  });

  test('unavailable quality keeps the running player and previous selection',
      () async {
    await controller.getPlayUrl(userInitiatedQualityChange: true);
    expect(controller.currentQuality, 0);
    expect(controller.currentQualityInfo.value, 'HD');
    expect(controller.playUrls, sources);
    expect(controller.currentLineIndex, 0);
    expect(controller.opens, 0);
    expect(controller.attempts, isEmpty);
  });

  test('new media open failure restores URLs and headers before reopening once',
      () async {
    final room = XiaohongshuSite.parseRoomSnapshotFromMap({
      'liveStatus': 'success',
      'roomInfo': {
        'status': 2,
        'pullConfig': {'quality': 'SD', 'url': 'https://a.example/sd.m3u8'},
      },
    }, roomId: controller.roomId);
    controller.detail.value = LiveRoomDetail(
      roomId: room.roomId,
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: true,
      url: room.url,
      data: room,
    );
    await controller.getPlayUrl(userInitiatedQualityChange: true);
    expect(controller.opens, 1);
    expect(controller.attempts, [0]);
    expect(controller.currentQuality, 0);
    expect(controller.playUrls, sources);
    expect(controller.playHeaders, {'Referer': 'room'});
  });
}
