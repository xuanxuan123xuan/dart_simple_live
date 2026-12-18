import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:media_kit_video/src/video_controller/android_video_controller/surface_binding.dart';
import 'package:simple_live_tv_app/modules/live_room/player/video_output_tracker.dart';

void main() {
  group('Android video output', () {
    late VideoOutputTracker tracker;
    setUp(() => tracker = VideoOutputTracker());

    String? sample(
      int seconds, {
      bool dimensions = true,
      bool surface = true,
      String vo = 'gpu',
      String configured = 'yes',
      String pts = '',
    }) =>
        tracker.observe(
          position: Duration(seconds: seconds),
          hasDimensions: dimensions,
          surfaceReady: surface,
          currentVo: vo,
          voConfigured: configured,
          videoPts: pts,
        );

    test('decoded dimensions alone do not prove a working output', () {
      for (final vo in ['null', 'gpu']) {
        tracker.reset();
        for (var i = 1; i <= 3; i++) {
          expect(sample(i * 3, vo: vo, surface: vo == 'null'),
              i == 3 ? isNotNull : isNull);
        }
      }
    });

    test('detects startup failure without a working vo', () {
      for (var i = 1; i <= 3; i++) {
        expect(sample(i * 3, dimensions: false, vo: '', configured: 'no'),
            i == 3 ? isNotNull : isNull);
      }
    });

    test('unavailable properties and transient loss do not force a switch', () {
      for (var i = 0; i < 12; i++) {
        expect(
            sample(i * 3,
                vo: '', configured: '', surface: i % 3 == 0, pts: 'N/A'),
            isNull);
      }
    });

    test('requires three frozen intervals with progressing playback', () {
      expect(sample(0, pts: '0'), isNull);
      expect(sample(3, pts: '0'), isNull);
      expect(sample(6, pts: '0'), isNull);
      expect(sample(9, pts: '9'), isNull);
      expect(sample(12, pts: '9'), isNull);
      expect(sample(15, pts: '9'), isNull);
      expect(sample(18, pts: '9'), isNotNull);
    });

    test('reset on buffering or pause discards earlier failed samples', () {
      expect(sample(0, vo: 'null'), isNull);
      expect(sample(3, vo: 'null'), isNull);
      tracker.reset();
      expect(sample(6, vo: 'null'), isNull);
      for (var i = 0; i < 8; i++) {
        expect(sample(6, pts: '6'), isNull);
      }
    });
  });

  test('a reused player switches output on load and keeps it after resize',
      () async {
    final writes = <String>[];
    final binding = AndroidSurfaceBinding(
      vo: 'gpu',
      compatibilityMode: false,
      writeProperty: (key, value) async => writes.add('$key=$value'),
    );
    await binding.updateSurface(wid: 12, width: 1920, height: 1080);
    await binding.initialize({'vo': 'null', 'hwdec': 'auto-safe'});
    var next =
        const VideoControllerConfiguration(vo: 'gpu', hwdec: 'auto-safe');
    final config =
        VideoControllerConfiguration(androidOutputForLoad: () => next)
            .copyWith(hwdec: 'auto-safe');
    Future<void> load() async {
      final output = config.androidOutputForLoad!();
      await binding.onUnload();
      writes.clear();
      await binding.onLoad(
          outputDriver: output.vo, hardwareDecoder: output.hwdec);
    }

    await load();
    expect(writes, ['vo=gpu']);
    next = const VideoControllerConfiguration(
        vo: 'mediacodec_embed', hwdec: 'mediacodec');
    await load();
    expect(writes, [
      'vo=null',
      'hwdec=mediacodec',
      'android-surface-size=1920x1080',
      'wid=12',
      'vo=mediacodec_embed',
      'vid=auto'
    ]);
    await binding.updateSurface(wid: 13, width: 1280, height: 720);
    expect(
        writes.sublist(writes.length - 2), ['vo=mediacodec_embed', 'vid=auto']);
    next = const VideoControllerConfiguration(vo: 'gpu', hwdec: 'no');
    await load();
    expect(writes, [
      'vo=null',
      'hwdec=no',
      'vid=auto',
      'android-surface-size=1280x720',
      'wid=13',
      'vo=gpu'
    ]);
    await load();
    expect(writes, ['vo=gpu']);
  });
}
