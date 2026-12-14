import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/mpv_ohos_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const method = MethodChannel('simple_live/ohos_mpv');
  const events = MethodChannel('simple_live/ohos_mpv_events');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('surface preserves landscape, portrait, square and cinema aspects', () {
    expect(mpvOhosSurfaceSize(const Size(1920, 1080)), const Size(1920, 1080));
    expect(mpvOhosSurfaceSize(const Size(720, 1280)), const Size(720, 1280));
    expect(mpvOhosSurfaceSize(const Size(1000, 1000)), const Size(1000, 1000));
    expect(mpvOhosSurfaceSize(const Size(1440, 1080)), const Size(1440, 1080));
    expect(mpvOhosSurfaceSize(const Size(3840, 1600)), const Size(3840, 1600));
    expect(mpvOhosSurfaceSize(const Size(721, 1281)), const Size(722, 1282));
    expect(mpvOhosSurfaceSize(Size.zero), const Size(1920, 1080));
  });
  test('orientation classifier ignores square intermediates', () {
    expect(mpvOhosVideoOrientation(const Size(960, 960)),
        MpvOhosVideoOrientation.unknown);
    expect(mpvOhosVideoOrientation(const Size(540, 960)),
        MpvOhosVideoOrientation.portrait);
    expect(mpvOhosVideoOrientation(const Size(1920, 1080)),
        MpvOhosVideoOrientation.landscape);
  });
  late List<MethodCall> calls;
  late Map<String, String> properties;
  Future<void> Function(MethodCall)? reconfigure;

  Future<void> emit(String kind, String name,
      {String value = '', int generation = 7, int playerId = 42}) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      events.name,
      codec.encodeSuccessEnvelope({
        'playerId': playerId,
        'kind': kind,
        'name': name,
        'value': value,
        'gen': generation,
      }),
      (_) => done.complete(),
    );
    await done.future;
  }

  setUp(() {
    calls = [];
    properties = {};
    reconfigure = null;
    messenger.setMockMethodCallHandler(events, (_) async => null);
    messenger.setMockMethodCallHandler(method, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'create':
          return {'playerId': 42, 'textureId': 3, 'generation': 7};
        case 'getSurfaceSize':
          return {'width': 1920, 'height': 1080};
        case 'getProperty':
          return properties[call.arguments['name']];
        case 'reconfigureSurface':
          await reconfigure?.call(call);
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(method, null);
    messenger.setMockMethodCallHandler(events, null);
  });

  Future<MpvOhosVideoController> open() async {
    final controller = MpvOhosVideoController(url: 'https://example.com/live');
    await controller.mpvCreate();
    await controller.mpvLoad(url: controller.dataSource);
    return controller;
  }

  Future<void> display(WidgetTester tester, int width, int height) async {
    properties.remove('video-params/w');
    properties.remove('video-params/h');
    properties.remove('video-params/rotate');
    properties['video-out-params/dw'] = '$width';
    properties['video-out-params/dh'] = '$height';
    await emit('property', 'video-out-params');
    await emit('property', 'video-out-params');
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  }

  Future<void> sourceDisplay(WidgetTester tester, int width, int height) async {
    properties['video-params/w'] = '$width';
    properties['video-params/h'] = '$height';
    properties['video-params/rotate'] = '0';
    properties['video-out-params/dw'] = '$width';
    properties['video-out-params/dh'] = '$height';
    await emit('property', 'video-out-params');
    await emit('property', 'video-out-params');
    await emit('property', 'video-params/w');
    await emit('property', 'video-params/h');
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  }

  Future<void> outputOnlyDisplay(
    WidgetTester tester,
    int width,
    int height,
  ) async {
    properties['video-out-params/dw'] = '$width';
    properties['video-out-params/dh'] = '$height';
    await emit('property', 'video-out-params');
    await emit('property', 'video-out-params');
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  }

  Future<MpvOhosVideoController> visible(WidgetTester tester) async {
    final controller = await open();
    await emit('event', 'file-loaded');
    await sourceDisplay(tester, 1920, 1080);
    await emit('event', 'video-frame-presented');
    return controller;
  }

  testWidgets('two instances share a channel but isolate events and disposal',
      (tester) async {
    final main = await open();
    messenger.setMockMethodCallHandler(method, (call) async {
      calls.add(call);
      if (call.method == 'create') {
        expect(call.arguments['role'], 'preview');
        return {'playerId': 43, 'textureId': 4, 'generation': 8};
      }
      return null;
    });
    final preview = MpvOhosVideoController(
      url: 'https://example.com/preview',
      role: MpvOhosRole.preview,
      initialVolume: 0,
    );
    await preview.mpvCreate();
    await preview.mpvLoad(url: preview.dataSource);
    expect(preview.value.volume, 0);
    await emit('event', 'file-loaded', playerId: 43);
    expect(main.fileLoaded, isFalse);
    expect(preview.fileLoaded, isFalse);
    await emit('event', 'file-loaded', playerId: 43, generation: 8);
    expect(preview.fileLoaded, isTrue);
    expect(main.fileLoaded, isFalse);
    await expectLater(preview.initializeRecordingBridge(), throwsStateError);
    await preview.dispose();
    expect(calls.last.arguments['playerId'], 43);
    await emit('event', 'file-loaded');
    expect(main.fileLoaded, isTrue);
    await main.dispose();
    expect(calls.last.arguments['playerId'], 42);
  });

  testWidgets('secondary decoders limit automatic software fallback',
      (tester) async {
    var next = 40;
    messenger.setMockMethodCallHandler(method, (call) async {
      calls.add(call);
      if (call.method == 'create') {
        next++;
        return {'playerId': next, 'textureId': next, 'generation': next};
      }
      return null;
    });
    final failures = <String>[];
    Future<MpvOhosVideoController> fallback() async {
      final tile = MpvOhosVideoController(
        url: 'https://example.com/tile',
        role: MpvOhosRole.tile,
        initialVolume: 0,
      )..onFatal = failures.add;
      await tile.mpvCreate();
      await tile.mpvLoad(url: tile.dataSource);
      await emit('event', 'file-loaded', playerId: next, generation: next);
      await tester.pump();
      for (var i = 0; i < 2; i++) {
        await emit('property', 'hwdec-current',
            playerId: next, generation: next, value: 'no');
        await tester.pump();
      }
      return tile;
    }

    final first = await fallback();
    expect(failures, isEmpty);
    final second = await fallback();
    expect(failures, ['鸿蒙解码资源不足']);
    await first.dispose();
    final third = await fallback();
    expect(failures, hasLength(1));
    await second.dispose();
    await third.dispose();
  });

  testWidgets('recording readiness follows only the active stream',
      (tester) async {
    final controller = await open();
    final changes = <bool>[];
    controller.onFileLoadedChanged = () => changes.add(controller.fileLoaded);
    await emit('event', 'file-loaded', generation: 6);
    expect(changes, isEmpty);
    await emit('event', 'file-loaded');
    await emit('event', 'file-loaded');
    await emit('event', 'end-file', generation: 6);
    expect(changes, [true]);
    await controller.mpvLoad(url: controller.dataSource);
    await emit('event', 'file-loaded');
    await emit('event', 'end-file');
    expect(changes, [true, false, true, false]);
    await controller.dispose();
  });

  testWidgets('initial geometry applies without the visible-playback debounce',
      (tester) async {
    final controller = await open();
    await emit('event', 'file-loaded');
    await display(tester, 720, 1280);
    await tester.pump(const Duration(milliseconds: 1));
    expect(controller.surfaceSize, const Size(720, 1280));
    await controller.dispose();
  });

  testWidgets('same-direction size jitter keeps the stable surface',
      (tester) async {
    final controller = await visible(tester);
    await display(tester, 1280, 720);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.surfaceSize, const Size(1920, 1080));
    // Arrives well inside the old five-second cooldown and two-percent cutoff.
    await display(tester, 1280, 728);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.surfaceSize, const Size(1920, 1080));
    await controller.dispose();
  });

  testWidgets('same-aspect source resolution changes resize the surface',
      (tester) async {
    final controller = await visible(tester);
    await sourceDisplay(tester, 1280, 720);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.surfaceSize, const Size(1280, 720));

    // A quality switch can keep the 16:9 aspect while changing the actual
    // decoded resolution. The source dimensions confirm this is a new stream
    // size, so the shared native buffer must follow it.
    await sourceDisplay(tester, 1920, 1080);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.value.size, const Size(1920, 1080));
    expect(controller.surfaceSize, const Size(1920, 1080));
    await controller.dispose();
  });

  testWidgets('new quality source replaces the previous native buffer size',
      (tester) async {
    final controller = await open();
    await emit('event', 'file-loaded');
    await sourceDisplay(tester, 1280, 720);
    await tester.pump(const Duration(milliseconds: 1));
    expect(controller.surfaceSize, const Size(1280, 720));

    await controller.mpvLoad(url: 'https://example.com/blue-ray.flv');
    await sourceDisplay(tester, 1920, 1080);
    // The URL load alone cannot confirm a new source's dimensions.
    expect(controller.surfaceSize, const Size(1280, 720));
    await emit('event', 'file-loaded');
    await sourceDisplay(tester, 1920, 1080);
    await tester.pump(const Duration(milliseconds: 1));
    expect(controller.value.size, const Size(1920, 1080));
    expect(controller.surfaceSize, const Size(1920, 1080));
    await controller.dispose();
  });

  testWidgets('in-flight same-aspect changes keep the latest source size',
      (tester) async {
    final controller = await visible(tester);
    final gate = Completer<void>();
    var updates = 0;
    reconfigure = (_) async {
      if (++updates == 1) await gate.future;
    };

    await sourceDisplay(tester, 1280, 720);
    await tester.pump(const Duration(milliseconds: 300));
    expect(updates, 1);
    await sourceDisplay(tester, 2560, 1440);
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(updates, 2);
    expect(controller.surfaceSize, const Size(2560, 1440));
    await controller.dispose();
  });

  testWidgets('surface rebuild feedback cannot flip a stable portrait stream',
      (tester) async {
    final controller = await visible(tester);
    final gate = Completer<void>();
    var updates = 0;
    reconfigure = (_) async {
      updates++;
      await gate.future;
    };

    await display(tester, 720, 1280);
    await tester.pump(const Duration(milliseconds: 1));
    expect(updates, 1);

    // Rebuilding the native VO can report the old landscape surface while the
    // portrait transaction is still in flight. Those samples must not queue a
    // second reconfigure back to landscape.
    await outputOnlyDisplay(tester, 1920, 1080);
    await tester.pump(const Duration(milliseconds: 1));
    expect(updates, 1);
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    expect(controller.surfaceSize, const Size(720, 1280));
    expect(updates, 1);
    await controller.dispose();
  });

  testWidgets('a meaningful source aspect change updates the surface',
      (tester) async {
    final controller = await visible(tester);
    await sourceDisplay(tester, 1440, 1080);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.value.size, const Size(1440, 1080));
    expect(controller.surfaceSize, const Size(1440, 1080));

    properties['video-out-params/dw'] = '0';
    properties['video-out-params/dh'] = '0';
    await emit('property', 'video-out-params');
    await emit('property', 'video-out-params');
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.surfaceSize, const Size(1440, 1080));
    await controller.dispose();
  });

  testWidgets('stable portrait can be corrected by two landscape samples',
      (tester) async {
    final controller = await open();
    await emit('event', 'file-loaded');
    await display(tester, 720, 1280);
    expect(controller.value.size, const Size(720, 1280));
    await sourceDisplay(tester, 1920, 1080);
    expect(controller.value.size, const Size(1920, 1080));
    expect(controller.stableDisplaySize, const Size(1920, 1080));
    expect(controller.surfaceSize, const Size(1920, 1080));
    await controller.dispose();
  });

  testWidgets('square samples do not change orientation', (tester) async {
    final controller = await open();
    await emit('event', 'file-loaded');
    await display(tester, 1000, 1000);
    expect(controller.value.size, Size.zero);
    expect(controller.stableDisplaySize, isNull);
    await sourceDisplay(tester, 1920, 1080);
    expect(controller.value.size, const Size(1920, 1080));
    await controller.dispose();
  });

  testWidgets('in-flight geometry updates serialize and keep the latest size',
      (tester) async {
    final controller = await visible(tester);
    final gate = Completer<void>();
    var updates = 0;
    reconfigure = (_) async {
      updates++;
      if (updates == 1) await gate.future;
    };
    await display(tester, 720, 1280);
    await tester.pump(const Duration(milliseconds: 300));
    await sourceDisplay(tester, 1920, 1080);
    expect(updates, 1);
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(updates, 2);
    expect(controller.surfaceSize, const Size(1920, 1080));
    await controller.dispose();
  });

  testWidgets('a failed update retries the newest size instead of the old one',
      (tester) async {
    final controller = await visible(tester);
    final gate = Completer<void>();
    var updates = 0;
    reconfigure = (_) async {
      if (++updates == 1) await gate.future;
    };
    await display(tester, 720, 1280);
    await tester.pump(const Duration(milliseconds: 300));
    await sourceDisplay(tester, 1440, 1080);
    gate.completeError(PlatformException(code: 'surface_busy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(updates, 2);
    expect(controller.surfaceSize, const Size(1440, 1080));
    await controller.dispose();
  });

  testWidgets('disposing cancels pending geometry work', (tester) async {
    final controller = await visible(tester);
    await display(tester, 1280, 720);
    await controller.dispose();
    await tester.pump(const Duration(seconds: 1));
    expect(calls.where((call) => call.method == 'reconfigureSurface'), isEmpty);
  });
  testWidgets(
      'opening a file without video does not satisfy first-frame timeout',
      (tester) async {
    final controller = await open();
    var frames = 0;
    controller.onFirstFrameDecoded = () => frames++;
    await emit('event', 'file-loaded');
    await tester.pump(const Duration(seconds: 4));
    expect(controller.visualReady, isFalse);
    expect(frames, 0);
    await controller.dispose();
  });

  testWidgets('old room events cannot reveal or end the new stream',
      (tester) async {
    final controller = await open();
    await emit('event', 'file-loaded');
    await emit('event', 'video-frame-presented', generation: 6);
    await emit('property', 'eof-reached', value: 'yes', generation: 6);
    expect(controller.visualReady, isFalse);
    expect(controller.eofReached, isFalse);
    properties.addAll({
      'video-out-params/dw': '1920',
      'video-out-params/dh': '1080',
    });
    await emit('property', 'video-out-params');
    await emit('property', 'video-out-params');
    await tester.pump();
    await tester.pump();
    await emit('event', 'video-frame-presented');
    expect(controller.visualReady, isTrue);
    await controller.dispose();
  });

  testWidgets('an ended stream cannot be revealed by a delayed fallback',
      (tester) async {
    final controller = await open();
    await emit('event', 'file-loaded');
    await emit('event', 'end-file', value: 'stop');
    properties.addAll({
      'core-idle': 'no',
      'video-out-params/dw': '1920',
      'video-out-params/dh': '1080',
    });
    await tester.pump(const Duration(seconds: 4));
    expect(controller.visualReady, isFalse);
    await controller.dispose();
  });

  test('volume, speed and looping use the owning mpv generation', () async {
    final controller = await open();
    calls.clear();
    await controller.setVolume(.4);
    await controller.setPlaybackSpeed(1.1);
    await controller.setLooping(false);
    final writes = calls.where((call) => call.method == 'setProperty').toList();
    expect(writes.map((call) => call.arguments['name']),
        ['volume', 'speed', 'loop-file']);
    expect(writes.every((call) => call.arguments['generation'] == 7), isTrue);
    expect(controller.value.playbackSpeed, 1.1);
    await expectLater(
        controller.setPlaybackSpeed(double.nan), throwsArgumentError);
    await controller.dispose();
  });

  test('stable fallback restores options on the reused mpv player', () async {
    final controller = await open();
    Map<String, String> writes() => {
          for (final call
              in calls.where((call) => call.method == 'setProperty'))
            call.arguments['name'] as String: call.arguments['value'] as String,
        };

    for (final experimental in [false, true, false]) {
      calls.clear();
      await controller.applyPlaybackProfile(lowLatency: experimental);
      final options = writes();
      expect(options['video-sync'], 'audio');
      expect(options['cache'], experimental ? 'no' : 'auto');
      expect(options['demuxer-lavf-o'], experimental ? 'fflags=+nobuffer' : '');
      expect(options['demuxer-lavf-analyzeduration'],
          experimental ? '0.5' : '1.5');
      expect(options['demuxer-max-back-bytes'], '100KiB');
      expect(options['demuxer-max-bytes'], '8MiB');
      expect(options['framedrop'], 'vo');
      expect(options['demuxer-lavf-probesize'], '1500000');
      expect(options['cache-pause'], 'no');
      expect(options['initial-audio-sync'], 'yes');
      expect(calls.every((call) => call.arguments['generation'] == 7), isTrue);
    }
    await controller.dispose();
  });

  test('a late creation is disposed without reopening a closed controller',
      () async {
    final gate = Completer<Object>();
    messenger.setMockMethodCallHandler(method, (call) async {
      calls.add(call);
      return call.method == 'create' ? gate.future : null;
    });
    final controller = MpvOhosVideoController(url: 'https://example.com/live');
    final creation = controller.mpvCreate();
    await controller.dispose();
    gate.complete({'playerId': 42, 'textureId': 3, 'generation': 7});
    await creation;
    expect(calls.last.method, 'dispose');
    expect(calls.last.arguments['generation'], 7);
    expect(calls.any((call) => call.method == 'getSurfaceSize'), isFalse);
  });
}
