import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_backend.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_player_configuration.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_player_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // No local-storage initialization is needed for controller tests.
  // ignore: must_call_super
  void onInit() {}
}

class _Player extends Fake implements MultiRoomBackend {
  @override
  Stream<Duration> get positions => const Stream.empty();
  @override
  String? get source => opened.lastOrNull;
  @override
  bool get playing => opened.isNotEmpty;
  @override
  bool get buffering => false;
  @override
  Duration get position => Duration.zero;
  @override
  Future<String?> property(String name) async => null;
  @override
  Future<void> writeSpeed(double speed) async {}

  final opened = <String>[];
  int stops = 0;

  @override
  Future<void> open(String url, Map<String, String>? headers, {required bool play}) async {
    opened.add(url);
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LivePlayQuality _quality(String name, int rate) =>
    LivePlayQuality(quality: name, data: rate);

class _Site extends DouyuSite {
  List<LivePlayQuality> qualities = [
    _quality('原画', 0),
    _quality('蓝光4M', 4),
    _quality('流畅', 2),
  ];
  final requestedRates = <int>[];
  int urlCalls = 0;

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
        url: '',
      );

  @override
  Future<List<LivePlayQuality>> getPlayQualites(
      {required LiveRoomDetail detail}) async {
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) async {
    urlCalls++;
    final rate = quality.data as int;
    requestedRates.add(rate);
    return LivePlayUrl(
      urls: ['https://example.test/$urlCalls/$rate'],
      actualQuality: _quality(rate == 0 ? '蓝光4M' : quality.quality, rate),
    );
  }
}

class _Controller extends MultiRoomPlayerController {
  _Controller(super.item, this._testPlayer)
      : super(
          configuration: const MultiRoomPlayerConfiguration(
            enableDanmaku: false,
            enableLiveHealthSampling: false,
            enableAutomaticRecovery: false,
          ),
        );

  final _Player _testPlayer;

  @override
  _Player get player => _testPlayer;
}

class _SingleRoomController extends LiveRoomController {
  _SingleRoomController(Site site) : super(pSite: site, pRoomId: '1');

  @override
  Future<void> initPlaylist({
    required int requestRevision,
    bool allowOhosAutoLineSelection = true,
    bool ohosPlaybackRecovery = false,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Settings settings;
  late _Site site;
  late _Player player;
  late _Controller controller;

  setUp(() {
    Get.testMode = true;
    settings = _Settings();
    settings.qualityLevel.value = 2;
    settings.autoSelectFastestLine.value = true;
    Get.put<AppSettingsController>(settings);
    site = _Site();
    player = _Player();
    controller = _Controller(
      MultiRoomItem(
        site: Site(
          id: 'douyu',
          name: '斗鱼',
          logo: '',
          liveSite: site,
        ),
        roomId: '1',
        userName: 'test',
        face: '',
      ),
      player,
    );
  });

  tearDown(() async {
    await controller.playerMutationsIdle;
    controller.onClose();
    await Future<void>.delayed(Duration.zero);
    Get.reset();
  });

  test('multi-room displays the actual quality of each requested stream',
      () async {
    await controller.load();

    expect(site.requestedRates, [0]);
    expect(controller.qualityIndex, 0);
    expect(controller.qualityInfo.value, '蓝光4M');
    expect(player.opened, ['https://example.test/1/0']);

    await controller.changeQuality(2);
    expect(site.requestedRates, [0, 2]);
    expect(controller.qualityIndex, 2);
    expect(controller.qualityInfo.value, '流畅');
    expect(player.opened, hasLength(2));
  });

  test('single-room displays the actual quality without changing its selection',
      () async {
    final single = _SingleRoomController(controller.item.site);
    single.detail.value = await site.getRoomDetail(roomId: '1');
    single.qualites.assignAll(site.qualities);
    single.currentQuality = 0;

    await single.getPlayUrl();

    expect(site.requestedRates, [0]);
    expect(single.currentQuality, 0);
    expect(single.currentQualityInfo.value, '蓝光4M');
    expect(single.playUrls, ['https://example.test/1/0']);
  });
}
