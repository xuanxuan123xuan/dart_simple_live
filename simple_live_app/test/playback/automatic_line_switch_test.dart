import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/services/live_link_health_models.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Room extends LiveRoomController {
  _Room() : super(pSite: Sites.allSites[Constant.kBiliBili]!, pRoomId: '123');

  final attempts = <int>[];
  final automaticOpen = Completer<bool>();
  int saves = 0;

  @override
  void saveQualityMemory({bool saveLine = false}) => saves++;

  @override
  void addSysMsg(String msg) {}

  @override
  Future<bool> setPlayer({
    bool refreshUrls = false,
    LiveReconnectReason? reconnectReason,
    bool? reconnectHostChanged,
  }) async {
    attempts.add(currentLineIndex);
    if (currentLineIndex == 1) return automaticOpen.future;
    return currentLineIndex == 0;
  }
}

void main() {
  late _Room room;
  tearDown(Get.reset);
  setUp(() {
    Get.put<AppSettingsController>(_Settings());
    room = _Room()
      ..currentLineIndex = 0
      ..playUrls.assignAll([
        'https://a.example/live.flv',
        'https://b.example/live.flv',
        'https://c.example/live.flv',
      ]);
  });

  test('failed background switch restores playback without saving the line',
      () async {
    final switched = room.changePlayLine(1, persist: false);
    room.automaticOpen.complete(false);
    await switched;
    expect(room.attempts, [1, 0]);
    expect(room.currentLineIndex, 0);
    expect(room.currentLineInfo.value, room.lineDisplayName(0));
    expect(room.saves, 0);
  });

  test('late failure cannot undo a manual selection', () async {
    final switched = room.changePlayLine(1, persist: false);
    await room.changePlayLine(2);
    room.automaticOpen.complete(false);
    await switched;
    expect(room.attempts, [1, 2]);
    expect(room.currentLineIndex, 2);
    expect(room.saves, 1);
  });

  test('error recovery never rolls back to the broken line', () async {
    room.automaticOpen.complete(false);
    await room.changePlayLine(
      1,
      persist: false,
      reconnectReason: LiveReconnectReason.automaticLineFailover,
    );
    expect(room.attempts, [1]);
    expect(room.saves, 0);
  });
}
