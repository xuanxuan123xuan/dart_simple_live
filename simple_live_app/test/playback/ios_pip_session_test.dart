import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
  late bool start;

  Future<void> open() => session.start(
        handle: 42,
        setVideoEnabled: (enabled) async => calls.add('video:$enabled'),
        activateAudio: () async => calls.add('audio'),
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
    prepare = start = true;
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
          return start;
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
        ['check', 'video:false', 'prepare', 'video:true', 'audio', 'start']);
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

  test('failed renderer switch restores video before a retry', () async {
    prepare = false;
    await expectLater(open(), throwsStateError);
    expect(calls, ['check', 'video:false', 'prepare', 'video:true']);
    calls.clear();
    needsSwitch = false;
    await open();
    await send('stopped');
    expect(calls, ['check', 'audio', 'start', 'restore:false']);
  });

  test('AVKit failure detaches the session and allows another request',
      () async {
    needsSwitch = false;
    start = false;
    await expectLater(open(), throwsStateError);
    await session.updatePlaying(false);
    start = true;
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
    expect(calls, ['check', 'video:false', 'prepare', 'video:true']);
  });
}
