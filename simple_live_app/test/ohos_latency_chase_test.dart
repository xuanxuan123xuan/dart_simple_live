import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/ohos_latency_chase.dart';

void main() {
  for (final interruption in [
    'heartbeat',
    'cache',
    'pause',
    'buffer',
    'close'
  ]) {
    test('OHOS chase caps speed and restores on $interruption', () async {
      final writes = <double>[];
      final chase = OhosLatencyChase(
        readSpeed: () async => 1.0,
        writeSpeed: (speed) async => writes.add(speed),
      );
      final start = DateTime(2026);
      Future<void> sample(int second, {String? fault}) {
        final now = start.add(Duration(seconds: second));
        return chase.sample(
          now: now,
          heartbeat: fault == 'heartbeat' ? start : now,
          cacheAt: fault == 'cache' ? start : now,
          cacheSeconds: 5,
          playing: fault != 'pause',
          buffering: fault == 'buffer',
        );
      }

      for (var i = 0; i < 22; i++) {
        await sample(i);
      }
      expect(writes.last, greaterThan(1));
      expect(writes, everyElement(lessThanOrEqualTo(1.02)));
      if (interruption == 'close') {
        await chase.close();
      } else {
        await sample(22, fault: interruption);
      }
      expect(writes.last, 1.0);
      await chase.close();
      final before = writes.length;
      await sample(23);
      expect(writes, hasLength(before));
    });
  }
}
