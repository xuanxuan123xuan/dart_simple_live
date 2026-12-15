import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OHOS build enables the Matroska muxer for the staged recorder', () {
    final ffmpeg = File(
      '../libmpv-ohos-master/scripts/ffmpeg.sh',
    ).readAsStringSync();

    expect(ffmpeg, contains('--enable-muxer=matroska'));
  });

  test('OHOS packages the recording build of libmpv', () {
    final packaged = File(
      'ohos/entry/src/main/cpp/third_party/libmpv/libmpv.so',
    ).readAsBytesSync();
    final integration = File(
      '../libmpv-ohos-master/integration/libs/arm64-v8a/libmpv.so',
    ).readAsBytesSync();
    // Both the demuxer and the recorder contain "matroska". These options
    // are specific to the writer and survive stripping.
    final binary = latin1.decode(packaged);
    for (final marker in [
      'stream-record',
      'cues_to_front',
      'reserve_index_space',
    ]) {
      expect(binary.contains('$marker\x00'), isTrue, reason: marker);
    }
    expect(binary == latin1.decode(integration), isTrue,
        reason: 'Integration and packaged libmpv must match');
  });

  test('ArkTS derives stream-record capability from native libmpv', () {
    final plugin = File(
      'ohos/entry/src/main/ets/plugins/OhosMpvPlugin.ets',
    ).readAsStringSync();

    expect(plugin, contains('recording && player !== this.mainPlayer'));
    expect(plugin, contains('mpvNapi.probeStreamRecord(this.playerId)'));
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
      contains('setStreamRecord(this.playerId, recordingPath, recordingGeneration)'),
    );
    expect(
      plugin,
      contains("setStreamRecord(this.playerId, '', call.argument('generation') as number)"),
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
