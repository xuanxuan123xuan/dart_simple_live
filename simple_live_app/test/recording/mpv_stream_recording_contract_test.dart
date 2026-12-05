import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OHOS build enables the Matroska muxer for the staged recorder', () {
    final ffmpeg = File(
      '../libmpv-ohos-master/scripts/ffmpeg.sh',
    ).readAsStringSync();

    expect(ffmpeg, contains('--enable-muxer=matroska'));
  });

  test('ArkTS derives stream-record capability from native libmpv', () {
    final plugin = File(
      'ohos/entry/src/main/ets/plugins/OhosMpvPlugin.ets',
    ).readAsStringSync();

    expect(plugin, contains('mpvNapi.probeStreamRecord()'));
    expect(
      File('ohos/entry/src/main/cpp/mpv_napi.cpp').readAsStringSync(),
      contains('mpv_get_property('),
    );
    expect(
      File('ohos/entry/src/main/cpp/types/libmpv_napi/index.d.ts')
          .readAsStringSync(),
      contains('setStreamRecord'),
    );
    expect(plugin, contains("'recordingTimeline': false"));
    expect(
      plugin,
      contains('setStreamRecord(recordingPath, recordingGeneration)'),
    );
    expect(
      plugin,
      contains("setStreamRecord('', call.argument('generation') as number)"),
    );
  });

  test('Dart recording bridge reuses the player event fan-out', () {
    final controller = File(
      'lib/modules/live_room/player/mpv_ohos_controller.dart',
    ).readAsStringSync();

    expect(controller, contains('StreamController<dynamic>.broadcast()'));
    expect(controller, contains('events: _eventFanout.stream'));
    expect(controller, contains('_eventFanout.add(event)'));
  });

  test('recording capability probing waits for the native mpv generation', () {
    final roomController = File(
      'lib/modules/live_room/live_room_controller.dart',
    ).readAsStringSync();

    expect(roomController, contains('await controller.waitUntilCreated();'));
  });
}
