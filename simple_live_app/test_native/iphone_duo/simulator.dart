import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/desktop_startup_args.dart';
import 'package:simple_live_app/app/glass_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/main.dart' as app;
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

const _duoUiTest = bool.fromEnvironment('DUO_UI_TEST', defaultValue: false);
const _duoAutoRoom = bool.fromEnvironment('DUO_AUTO_ROOM', defaultValue: false);

// Separate Flutter target for the GitHub Actions preview. It deliberately
// observes the current system pose and never tries to change Device Hub pose.
Future<void> main(List<String> args) async {
  if (!kDebugMode ||
      !Platform.isIOS ||
      (!_duoUiTest && Platform.environment['DUO_UI_TEST'] != '1')) {
    throw UnsupportedError('Duo preview requires an iOS debug simulator');
  }
  WidgetsFlutterBinding.ensureInitialized();
  DesktopStartupArgs.initialize(args);
  final output =
      await Directory('${(await getApplicationDocumentsDirectory()).path}/Duo')
          .create();
  String? initializationError;
  try {
    await app.initializeApplication(args).timeout(const Duration(seconds: 60));
  } catch (error, stackTrace) {
    initializationError = error.runtimeType.toString();
    File('${output.path}/initialization-error.txt').writeAsStringSync(
      'stage=initializeApplication\n'
      'error=$initializationError\n'
      'message=${error.toString().split('\n').first}\n'
      'stack=${stackTrace.toString().split('\n').take(8).join(' | ')}\n',
    );
  }
  if (initializationError != null) {
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Text(
            'Duo 初始化失败\n$initializationError',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ));
    await WidgetsBinding.instance.endOfFrame;
    return;
  }
  AppSettingsController.instance.firstRun = false;
  AppSettingsController.instance.iosNativeTabs.value = true;
  AppUpdateService.instance.autoCheckEnabled.value = false;
  runApp(AppGlassController.wrap(const app.MyApp()));
  await WidgetsBinding.instance.endOfFrame;
  _startStateJournal(output);
  if (_duoAutoRoom || Platform.environment['DUO_AUTO_ROOM'] == '1') {
    unawaited(Future<void>.delayed(const Duration(seconds: 12), commandRoom));
  }
}

void _startStateJournal(Directory output) {
  final stateFile = File('${output.path}/live-state.json');
  Timer.periodic(const Duration(seconds: 1), (_) {
    try {
      stateFile.writeAsStringSync(jsonEncode(snapshot()));
    } catch (_) {
      // A route transition can briefly lack a controller.
    }
  });
}

Future<void> commandRoom() async {
  try {
    const source = String.fromEnvironment('DUO_SOURCE', defaultValue: 'fixture');
    const id = String.fromEnvironment('DUO_ROOM', defaultValue: '100');
    final site = source == 'fixture'
        ? Site(
            id: 'duo',
            name: '本地测试',
            logo: 'assets/images/douyu.png',
            liveSite: await _Fixture.create(),
          )
        : Sites.allSites[source]!;
    Get.toNamed<void>(RoutePath.kLiveRoomDetail,
        arguments: site, parameters: {'roomId': id});
    await WidgetsBinding.instance.endOfFrame;
  } catch (error, stackTrace) {
    debugPrint('Duo automatic room failed: $error\n$stackTrace');
  }
}

LiveRoomController get room => Get.find<LiveRoomController>();

Map<String, Object?> snapshot() {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final inRoom = Get.isRegistered<LiveRoomController>();
  final player = inRoom ? room.player.state : null;
  return {
    ...IphoneDuoPostureService.instance.layout.value.toMap(),
    'screen': [
      view.physicalSize.width / view.devicePixelRatio,
      view.physicalSize.height / view.devicePixelRatio,
    ],
    'keyboard': view.viewInsets.bottom / view.devicePixelRatio,
    'room': inRoom,
    'loaded': inRoom && room.detail.value != null && !room.loadError.value,
    'fullscreen': inRoom && room.fullScreenState.value,
    'playing': player?.playing ?? false,
    'positionMs': player?.position.inMilliseconds,
    'videoWidth': player?.width,
    'videoHeight': player?.height,
    'route': Get.currentRoute.split('?').first,
  };
}

class _Fixture extends LiveSite {
  _Fixture(this.video);
  final String video;

  static Future<_Fixture> create() async {
    final file = File('${(await getTemporaryDirectory()).path}/duo.mp4');
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-f',
      'lavfi',
      '-i',
      'testsrc2=size=640x360:rate=15',
      '-t',
      '120',
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-pix_fmt',
      'yuv420p',
      file.path,
    ]);
    if (!ReturnCode.isSuccess(await session.getReturnCode())) {
      throw StateError('FFmpeg could not generate the fixture');
    }
    return _Fixture(file.uri.toString());
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async =>
      LiveRoomDetail(
          roomId: roomId,
          title: '折叠屏直播间 · 本地测试',
          userName: 'Simple Live',
          cover: '',
          userAvatar: '',
          online: 128,
          status: true,
          url: '',
          danmakuData: roomId);

  @override
  Future<bool> getLiveStatus({required String roomId}) async => true;

  @override
  Future<List<LivePlayQuality>> getPlayQualites(
          {required LiveRoomDetail detail}) async =>
      [LivePlayQuality(quality: '原画', data: video)];

  @override
  Future<LivePlayUrl> getPlayUrls(
          {required LiveRoomDetail detail,
          required LivePlayQuality quality}) async =>
      LivePlayUrl(urls: [video]);

  @override
  LiveDanmaku getDanmaku() => _Chat();
}

class _Chat extends LiveDanmaku {
  Timer? timer;

  @override
  Future<void> start(dynamic args) async {
    onReady?.call();
    const messages = ['画面很清晰', '这里是聊天区', '试试旋转屏幕', '弹幕在播放', '晚上好'];
    timer = Timer.periodic(const Duration(milliseconds: 900), (t) {
      onMessage?.call(LiveMessage(
          type: LiveMessageType.chat,
          userName: '观众${t.tick}',
          message: messages[t.tick % messages.length],
          color: LiveMessageColor.white));
    });
  }

  @override
  Future<void> stop() async => timer?.cancel();
}
