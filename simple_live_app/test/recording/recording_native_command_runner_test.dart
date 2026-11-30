import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/recording/recording_native_command_runner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('simple_live/ohos_mpv');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('maps native recording methods and generation arguments', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'recordingPollJob') {
        return <String, dynamic>{'generation': 41};
      }
      if (call.method == 'recordingInit') {
        return <String, dynamic>{'generation': 41, 'nativeRecording': true};
      }
      if (call.method == 'recordingStartJob') {
        return <String, dynamic>{'generation': 41, 'path': '/tmp/capture.mkv'};
      }
      if (call.method == 'getRecordingCapabilities') {
        return <String, dynamic>{'nativeRecording': false};
      }
      return null;
    });
    final runner = MethodChannelRecordingNativeCommandRunner(channel: channel);

    await runner.initialize(generation: 41);
    await runner.start(generation: 41, path: '/tmp/capture.mkv');
    await runner.stop(generation: 41);
    await runner.poll(generation: 41);
    await runner.capabilities(generation: 41);
    await runner.release(generation: 41);

    expect(
      calls.map((call) => call.method),
      [
        'recordingInit',
        'recordingStartJob',
        'recordingCancelJob',
        'recordingPollJob',
        'getRecordingCapabilities',
        'recordingReleaseJob',
      ],
    );
    expect(calls[0].arguments, {'generation': 41});
    expect(calls[1].arguments, {
      'generation': 41,
      'path': '/tmp/capture.mkv',
    });
    expect(calls[2].arguments, {'generation': 41});
    expect(calls[3].arguments, {'generation': 41});
    expect(calls[4].arguments, {'generation': 41});
    expect(calls[5].arguments, {'generation': 41});
  });

  test('propagates stale generation errors without changing the method name',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'stale_player',
        message: 'Playback session has been replaced.',
      );
    });
    final runner = MethodChannelRecordingNativeCommandRunner(channel: channel);

    await expectLater(
      runner.start(generation: 12, path: '/tmp/capture.mkv'),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'stale_player',
        ),
      ),
    );
  });
}
