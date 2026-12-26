import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/background_playback_service.dart';
import 'package:simple_live_app/services/ios_pip_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('simple_live/ios_pip_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late IosPipSession session;
  late List<String> calls;
  bool? needsSwitch;
  late bool prepare;
  PlatformException? startFailure;
  final rejected = PlatformException(code: 'pip_start_failed', details: {
    'domain': 'AVKitErrorDomain',
    'code': -1001,
    'reason': '视频窗口未激活',
  });

  Future<void> open({Future<void> Function()? activateAudio}) => session.start(
        handle: 42,
        setVideoEnabled: (enabled) async => calls.add('video:$enabled'),
        activateAudio: activateAudio ?? () async => calls.add('audio'),
        canStart: () => true,
      );

  Future<void> send(String name, {int handle = 42, bool restoring = false}) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(name, {
          'handle': handle,
          'restoring': restoring,
        })),
        (_) {},
      );

  setUp(() {
    calls = [];
    needsSwitch = true;
    prepare = true;
    startFailure = null;
    session = IosPipSession(
      channel: channel,
      onControl: (action) async => calls.add(action),
      onStopped: (restore) async => calls.add('restore:$restore'),
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['handle'], 42);
      calls.add(call.method);
      switch (call.method) {
        case 'check':
          return needsSwitch;
        case 'prepare':
          return prepare;
        case 'start':
          if (startFailure != null) throw startFailure!;
          return true;
        case 'playing':
          expect(call.arguments['playing'], isFalse);
      }
      return null;
    });
  });

  tearDown(() async {
    await session.stop();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('switches output once and keeps the same player for PiP controls',
      () async {
    await open();
    await open();
    expect(calls,
        ['check', 'audio', 'video:false', 'prepare', 'video:true', 'start']);
    calls.clear();
    await send('pause', handle: 99);
    await send('pause');
    await session.updatePlaying(false);
    await send('play');
    await send('stopped', restoring: true);
    await session.updatePlaying(false);
    await session.stop();
    expect(calls, ['pause', 'playing', 'play', 'restore:true']);
  });

  test('unsupported devices leave the video and audio alone', () async {
    needsSwitch = null;
    await expectLater(open(), throwsUnsupportedError);
    expect(calls, ['check']);
  });

  test('OSStatus -50 aborts before switching tracks and allows a retry',
      () async {
    const audio = MethodChannel('simple_live/ios_pip_audio_test');
    final service = BackgroundPlaybackService.test(channel: audio);
    var rejectAudio = true;
    messenger.setMockMethodCallHandler(audio, (call) async {
      calls.add('audio:${call.method}');
      if (rejectAudio) {
        throw PlatformException(
          code: 'AUDIO_SESSION_START_FAILED',
          details: {'domain': 'NSOSStatusErrorDomain', 'code': -50},
        );
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(audio, null));
    Future<void> activate() => service.start(requireAudioSession: true);

    await expectLater(
      open(activateAudio: activate),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'AUDIO_SESSION_START_FAILED')
          .having((e) => e.details['code'], 'OSStatus', -50)),
    );
    expect(calls, ['check', 'audio:start']);

    calls.clear();
    rejectAudio = false;
    await open(activateAudio: activate);
    expect(calls, [
      'check',
      'audio:start',
      'video:false',
      'prepare',
      'video:true',
      'start',
    ]);
  });

  test('failed renderer switch restores video before a retry', () async {
    prepare = false;
    await expectLater(open(), throwsStateError);
    expect(calls, ['check', 'audio', 'video:false', 'prepare', 'video:true']);
    calls.clear();
    needsSwitch = false;
    await open();
    await send('stopped');
    expect(calls, ['check', 'audio', 'start', 'restore:false']);
  });

  test('AVKit -1001 retries once without replacing the renderer again',
      () async {
    const audio = MethodChannel('simple_live/ios_pip_active_audio_test');
    final service = BackgroundPlaybackService.test(channel: audio);
    messenger.setMockMethodCallHandler(audio, (call) async {
      calls.add('audio:${call.method}');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(audio, null));
    await service.start();
    await service.start();
    expect(calls, ['audio:start']);
    calls.clear();
    startFailure = rejected;
    await open(activateAudio: () async {
      if (calls.contains('start')) startFailure = null;
      await service.start(requireAudioSession: true);
    });
    await send('pause');
    await session.stop();
    expect(calls, [
      'check',
      'audio:start',
      'video:false',
      'prepare',
      'video:true',
      'start',
      'audio:start',
      'start',
      'pause',
      'stop',
    ]);
  });

  test('persistent -1001 reports the system reason and detaches', () async {
    needsSwitch = false;
    startFailure = rejected;
    await expectLater(
      open(),
      throwsA(isA<PlatformException>().having(
        IosPipSession.failureMessage,
        'user message',
        allOf(contains('-1001'), contains('视频窗口未激活')),
      )),
    );
    await send('pause');
    await session.stop();
    expect(calls, ['check', 'audio', 'start', 'audio', 'start']);
  });

  test('closing during reactivation cancels the retry', () async {
    needsSwitch = false;
    startFailure = rejected;
    await expectLater(
      open(activateAudio: () async {
        calls.add('audio');
        if (calls.contains('start')) await session.stop();
      }),
      throwsStateError,
    );
    expect(calls, ['check', 'audio', 'start', 'audio', 'stop']);
  });

  test('a different error domain with code -1001 does not retry', () async {
    needsSwitch = false;
    startFailure = PlatformException(code: 'pip_start_failed', details: {
      'domain': 'NSURLErrorDomain',
      'code': -1001,
    });
    await expectLater(open(), throwsA(isA<PlatformException>()));
    expect(calls, ['check', 'audio', 'start']);
  });

  test('legacy failure preserves the native error and allows another request',
      () async {
    needsSwitch = false;
    startFailure = PlatformException(code: 'pip_start_failed', details: -1001);
    await expectLater(
      open(),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'pip_start_failed')
          .having((e) => e.details, 'native code', -1001)),
    );
    await session.updatePlaying(false);
    startFailure = null;
    await open();
    await session.stop();
    await session.stop();
    expect(
        calls, ['check', 'audio', 'start', 'check', 'audio', 'start', 'stop']);
  });

  test('closing while preparing restores video without starting PiP', () async {
    final preparing = Completer<void>();
    final release = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'prepare') {
        preparing.complete();
        await release.future;
      }
      return true;
    });
    final opening = open();
    await preparing.future;
    await session.stop();
    release.complete();
    await expectLater(opening, throwsStateError);
    expect(calls, ['check', 'audio', 'video:false', 'prepare', 'video:true']);
  });
}
