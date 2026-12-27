import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/live_frame_timings.dart';

void main() {
  testWidgets('UI timing batches distinguish rendering stalls and reset on exit',
      (tester) async {
    final reports = <String>[];
    final timings = LiveFrameTimings(reports.add);
    addTearDown(timings.stop);
    FrameTiming frame(int start, int raster) => FrameTiming(
          vsyncStart: start,
          buildStart: start + 500,
          buildFinish: start + 9500,
          rasterStart: start + 10000,
          rasterFinish: start + 10000 + raster,
          rasterFinishWallTime: start + 10000 + raster,
        );

    timings.start();
    timings.start();
    final deliver = tester.binding.platformDispatcher.onReportTimings!;
    deliver([frame(0, 30000), frame(20000, 2000)]);
    expect(reports, isEmpty);
    deliver([frame(5000000, 4000)]);
    expect(reports, hasLength(1));
    expect(reports.single, contains('frames=3 spanMs=5000'));
    expect(reports.single, contains('buildOver8333us=3'));
    expect(reports.single, contains('buildOver16666us=0'));
    expect(reports.single, contains('rasterMaxUs=30000'));
    expect(reports.single, contains('rasterOver16666us=1'));

    deliver([frame(5100000, 1000)]);
    timings.stop();
    timings.stop();
    expect(reports, hasLength(2));
    expect(reports.last, contains('frames=1'));
    expect(reports.last, contains('rasterMaxUs=1000'));
    expect(reports.last, contains('rasterOver16666us=0'));
  });
}
