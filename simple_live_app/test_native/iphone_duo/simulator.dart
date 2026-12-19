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
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/main.dart' as app;
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

// Separate Flutter target. No test handlers are imported by lib/main.dart.
Future<void> main(List<String> args) async {
  if (!kDebugMode ||
      !Platform.isIOS ||
      Platform.environment['DUO_UI_TEST'] != '1') {
    throw UnsupportedError('Duo UI tests require an iOS debug simulator');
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
    await _serveDiagnostic(output, initializationError);
    return;
  }
  AppSettingsController.instance.firstRun = false;
  AppSettingsController.instance.iosNativeTabs.value = true;
  AppUpdateService.instance.autoCheckEnabled.value = false;
  final errors = File('${output.path}/flutter-errors.txt');
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    previous?.call(details);
    // Never export request URLs, response payloads or account information.
    if (details.library == 'rendering library' ||
        details.library == 'widgets library') {
      errors.writeAsStringSync(
        '${details.library} ${details.exception.runtimeType} '
        'overflow=${details.exceptionAsString().contains("overflowed")}\n',
        mode: FileMode.append,
      );
    }
  };
  runApp(AppGlassController.wrap(const app.MyApp()));
  await WidgetsBinding.instance.endOfFrame;
  _startStateJournal(output);
  if (Platform.environment['DUO_AUTO_ROOM'] == '1') {
    unawaited(Future<void>.delayed(const Duration(seconds: 12), commandRoom));
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 19347);
  await for (final request in server) {
    try {
      if (request.method != 'POST') throw ArgumentError('POST required');
      final name = request.uri.pathSegments.single;
      if (name == 'capture') {
        final key = request.uri.queryParameters['name'] ?? '';
        if (key != 'startup-home' &&
            !RegExp(r'^[0-9]{2}-[a-z0-9-]{1,48}$').hasMatch(key)) {
          throw ArgumentError('Invalid screenshot name');
        }
        final sink = File('${output.path}/$key.png').openWrite();
        await sink.addStream(request);
        await sink.close();
        final data = snapshot();
        File('${output.path}/$key.json').writeAsStringSync(jsonEncode(data));
        request.response.write(jsonEncode(data));
      } else {
        await command(name);
        request.response.write(jsonEncode(snapshot()));
      }
    } catch (e) {
      request.response.statusCode = 500;
      request.response.write(e.runtimeType.toString());
    } finally {
      await request.response.close();
    }
  }
}

void _startStateJournal(Directory output) {
  final stateFile = File('${output.path}/live-state.json');
  Timer.periodic(const Duration(seconds: 1), (_) {
    try {
      stateFile.writeAsStringSync(jsonEncode(snapshot()));
    } catch (_) {
      // The first frame after a route transition can briefly lack a controller.
    }
  });
}

Future<void> commandRoom() async {
  try {
    await command('room');
  } catch (error, stackTrace) {
    debugPrint('Duo automatic room failed: $error\n$stackTrace');
  }
}

Future<void> _serveDiagnostic(Directory output, String error) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 19347);
  await for (final request in server) {
    try {
      if (request.method != 'POST') throw ArgumentError('POST required');
      final name = request.uri.pathSegments.single;
      final data = <String, Object?>{
        'supported': false,
        'layoutKind': 'unknown',
        'posture': 'unknown',
        'divisionAxis': 'none',
        'hingeStatus': 'unknown',
        'initializationError': error,
        'loaded': false,
        'playing': false,
        'room': false,
        'route': '/',
      };
      if (name == 'capture') {
        final key = request.uri.queryParameters['name'] ?? '';
        if (key != 'startup-home' &&
            !RegExp(r'^[0-9]{2}-[a-z0-9-]{1,48}$').hasMatch(key)) {
          throw ArgumentError('Invalid screenshot name');
        }
        final sink = File('${output.path}/$key.png').openWrite();
        await sink.addStream(request);
        await sink.close();
        File('${output.path}/$key.json').writeAsStringSync(jsonEncode(data));
      }
      request.response.write(jsonEncode(data));
    } catch (e) {
      request.response.statusCode = 500;
      request.response.write(e.runtimeType.toString());
    } finally {
      await request.response.close();
    }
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
      view.physicalSize.height / view.devicePixelRatio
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

Future<void> command(String action) async {
  switch (action) {
    case 'state':
      return;
    case 'room':
      const source =
          String.fromEnvironment('DUO_SOURCE', defaultValue: 'fixture');
      const id = String.fromEnvironment('DUO_ROOM', defaultValue: '100');
      final site = source == 'fixture'
          ? Site(
              id: 'duo',
              name: '本地测试',
              logo: 'assets/images/douyu.png',
              liveSite: await _Fixture.create())
          : Sites.allSites[source]!;
      Get.toNamed<void>(RoutePath.kLiveRoomDetail,
          arguments: site, parameters: {'roomId': id});
      break;
    case 'more':
      const LiveRoomPage().showMore();
      break;
    case 'keyboard':
      unawaited(Utils.showEditTextDialog('', title: '输入测试', hintText: '请输入文字'));
      break;
    case 'dismiss':
      Get.back<void>();
      break;
    case 'fullscreen':
      await room.enterFullScreen();
      break;
    case 'exit':
      await room.exitFull();
      break;
    default:
      throw ArgumentError('Unknown action');
  }
  await WidgetsBinding.instance.endOfFrame;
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
