import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/routes/ios_pip_room_route.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/playback_display_coordinator.dart';
import 'package:simple_live_app/services/player_resource_lifecycle.dart';

class _Player extends Fake implements Player {
  @override
  PlayerState get state => const PlayerState(playing: true);

  @override
  Future<int> get handle async => 42;
}

class _Room extends LiveRoomController {
  _Room(String id)
      : super(pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: id);

  @override
  final player = _Player();
  @override
  bool get listeningRecordingBusy => false;
  @override
  bool get backgroundPlaybackAllowed => iosPipActive.value;

  @override
  // ignore: must_call_super
  void onInit() => playerViewReady.value = true;

  @override
  // ignore: must_call_super
  void onClose() {
    unawaited(releasePlaybackDisplayLease());
    PlayerRetirementCoordinator.shared.retire(
      playerLifecycleInstanceId,
      closeListeningSession(),
    );
  }
}

void main() {
  const channel = MethodChannel('simple_live/ios_pip');
  final site = Sites.allSites[Constant.kBiliBili]!;
  late List<String> calls;
  late Completer<bool> accepted;
  late _Room room;

  void open(String id) {
    Get.toNamed(RoutePath.kLiveRoomDetail,
        arguments: {'site': site}, parameters: {'roomId': id});
  }

  Future<void> mount(WidgetTester tester) async {
    Get.put(PlaybackDisplayCoordinator(), permanent: true);
    calls = [];
    accepted = Completer<bool>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'check') return false;
      if (call.method == 'start') return accepted.future;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      Get.reset();
    });
    await tester.pumpWidget(GetMaterialApp(
      builder: FlutterSmartDialog.init(),
      home: const Text('列表'),
      getPages: [
        GetPage(
          name: RoutePath.kLiveRoomDetail,
          transition: Transition.cupertino,
          popGesture: true,
          binding: BindingsBuilder<LiveRoomController>.put(() {
            final id = Get.parameters['roomId']!;
            return IosPipRoomRoute.takeDetached(Get.arguments['site'].id, id) ??
                _Room(id);
          }, permanent: true),
          page: () => IosPipRoomRoute(
            child: Text('房间${Get.find<LiveRoomController>().roomId}'),
          ),
        ),
      ],
    ));
    open('1');
    await tester.pumpAndSettle();
    room = Get.find<LiveRoomController>() as _Room;
    expect(find.text('房间1'), findsOneWidget);
  }

  Future<void> start(WidgetTester tester) async {
    final starting = room.startIosPip();
    await tester.pump();
    accepted.complete(true);
    await starting;
    expect(calls, ['check', 'start']);
  }

  Future<void> stopped(WidgetTester tester, {required bool restore}) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall('stopped', {
        'handle': 42,
        'restoring': restore,
      })),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  testWidgets('normal back releases the room', (tester) async {
    await mount(tester);
    Get.back();
    await tester.pumpAndSettle();
    expect(room.isClosed, isTrue);
    expect(Get.isRegistered<LiveRoomController>(), isFalse);
  });

  testWidgets('back while loading keeps PiP until the user closes it',
      (tester) async {
    await mount(tester);
    final starting = room.startIosPip();
    await tester.pump();
    Get.back();
    await tester.pumpAndSettle();
    expect(room.isClosed, isFalse);
    accepted.complete(true);
    await starting;
    expect(find.text('列表'), findsOneWidget);
    expect(calls, ['check', 'start']);
    await stopped(tester, restore: false);
    expect(find.text('列表'), findsOneWidget);
    expect(room.isClosed, isTrue);
    expect(Get.isRegistered<LiveRoomController>(), isFalse);
  });

  testWidgets('a failed start after back releases playback', (tester) async {
    await mount(tester);
    final starting = room.startIosPip();
    await tester.pump();
    Get.back();
    await tester.pumpAndSettle();
    accepted.complete(false);
    await starting;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('列表'), findsOneWidget);
    expect(room.isClosed, isTrue);
    expect(Get.isRegistered<LiveRoomController>(), isFalse);
  });

  testWidgets('only a completed swipe hands off the player', (tester) async {
    await mount(tester);
    await start(tester);
    final swipe = await tester.startGesture(const Offset(2, 300));
    await swipe.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(Get.key.currentState!.userGestureInProgress, isTrue);
    await swipe.cancel();
    await tester.pumpAndSettle();
    expect(room.onDetachedPipEnded, isNull);
    await tester.dragFrom(const Offset(2, 300), const Offset(640, 0));
    await tester.pumpAndSettle();
    expect(find.text('列表'), findsOneWidget);
    expect(room.isClosed, isFalse);
    expect(calls, ['check', 'start']);
    await stopped(tester, restore: false);
    expect(room.isClosed, isTrue);
  });

  for (final duringPop in [false, true]) {
    testWidgets('restore reuses playback (duringPop=$duringPop)',
        (tester) async {
      await mount(tester);
      await start(tester);
      Get.back();
      if (!duringPop) await tester.pumpAndSettle();
      await stopped(tester, restore: true);
      expect(Get.find<LiveRoomController>(), same(room));
      expect(find.text('房间1'), findsOneWidget);
      expect(calls, ['check', 'start']);
      Get.back();
      await tester.pumpAndSettle();
      expect(find.text('列表'), findsOneWidget);
      expect(room.isClosed, isTrue);
    });
  }

  for (final id in ['1', '2']) {
    testWidgets('opening room $id ends detached PiP once', (tester) async {
      await mount(tester);
      await start(tester);
      Get.back();
      await tester.pumpAndSettle();
      expect(room.isClosed, isFalse);
      final staleRestore = room.onDetachedPipEnded!;
      open(id);
      await tester.pumpAndSettle();
      staleRestore(true);
      await tester.pumpAndSettle();
      expect(find.text('房间$id'), findsOneWidget);
      expect(Get.find<LiveRoomController>() == room, id == '1');
      expect(room.isClosed, id != '1');
      expect(calls, ['check', 'start', 'stop']);
      Get.back();
      await tester.pumpAndSettle();
      expect(Get.isRegistered<LiveRoomController>(), isFalse);
    });
  }
}
