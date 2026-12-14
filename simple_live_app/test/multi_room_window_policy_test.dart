import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_backend.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_adaptive_quality.dart';

void main() {
  test('OHOS preview and grids select the best rendition within budget', () {
    const labels = ['原画', '蓝光1080P', '720P', '540p', '480P', '360P'];
    expect(ohosInitialQuality(labels, preview: true, rooms: 2), 4);
    expect(ohosInitialQuality(labels, preview: false, rooms: 2), 2);
    expect(ohosInitialQuality(labels, preview: false, rooms: 3), 3);
    expect(ohosInitialQuality(labels, preview: false, rooms: 4), 3);
    expect(ohosInitialQuality(['原画', '流畅'], preview: true, rooms: 2), 1);
  });

  test('dropped frames need a valid baseline from the same source', () {
    final monitor = MultiRoomFrameDropMonitor();
    bool sample(int second, int? count, {bool paused = false, int start = 0}) =>
        monitor.sample(
          MultiRoomPlaybackTelemetry(
            roomKey: 'one',
            sampledAt: DateTime.utc(2026, 1, 1, 0, 0, second),
            lastOpenedAt: DateTime.utc(2026, 1, 1, 0, 0, start),
            paused: paused,
            isBuffering: false,
            bufferingCount: 0,
            bufferingDuration: Duration.zero,
            qualityIndex: 0,
            qualityCount: 3,
          ),
          count,
        );
    expect(sample(0, 0), isFalse);
    expect(sample(5, 2), isFalse);
    expect(sample(10, 25), isTrue);
    expect(sample(15, 105, start: 12), isFalse);
    expect(sample(20, 5, start: 12), isFalse);
    expect(sample(25, 95, paused: true), isFalse);
    expect(sample(30, 190), isFalse);
    expect(sample(35, null), isFalse);
    expect(sample(40, 300), isFalse);
    monitor.retain({});
    expect(sample(45, 400), isFalse);
  });

  test('mobile grid requires a 600 logical pixel short side', () {
    expect(PlatformUtils.supportsMultiRoomSize(599), isFalse);
    expect(PlatformUtils.supportsMultiRoomSize(600), isTrue);
    expect(PlatformUtils.supportsMultiRoomSize(601), isTrue);
    expect(PlatformUtils.mobileMultiRoomMax, 4);
  });

  test('background suspension affects even the focused tile', () {
    for (final key in ['primary', 'secondary']) {
      for (final focus in [null, 'primary']) {
        for (final background in [false, true]) {
          expect(
            shouldSuspendMultiRoomPlaybackForFocus(
              roomKey: key,
              focusedRoomKey: focus,
              suspendedForBackground: background,
            ),
            background || (focus != null && key != focus),
          );
        }
      }
    }
  });
}
