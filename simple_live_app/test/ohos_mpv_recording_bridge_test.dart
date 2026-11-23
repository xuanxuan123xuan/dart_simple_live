import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/recording/ohos_mpv_recording_bridge.dart';
import 'package:simple_live_app/services/recording/recording_native_command_runner.dart';

class _Runner implements RecordingNativeCommandRunner {
  final calls = <String>[];
  @override
  Future<void> initialize({required int generation}) async {
    calls.add('init:$generation');
  }
  @override
  Future<void> start({required int generation, required String path}) async {
    calls.add('start:$generation:$path');
  }
  @override
  Future<void> stop({required int generation}) async {
    calls.add('stop:$generation');
  }
  @override
  Future<void> release({required int generation}) async {
    calls.add('release:$generation');
  }
  @override
  Future<Map<String, dynamic>> poll({required int generation}) async =>
      {'generation': generation};
  @override
  Future<Map<String, dynamic>> capabilities() async =>
      {'streamRecord': true};
}

void main() {
  test('serializes start and makes stop idempotent', () async {
    final runner = _Runner();
    final bridge = OhosMpvRecordingBridge(
      generation: 7,
      commands: runner,
      events: const Stream.empty(),
    );
    await bridge.start('/tmp/a b.flv');
    expect(bridge.state, OhosMpvRecordingState.recording);
    await expectLater(bridge.start('/tmp/second.flv'), throwsStateError);
    await Future.wait([bridge.stop(), bridge.stop()]);
    expect(runner.calls, ['init:7', 'start:7:/tmp/a b.flv', 'stop:7']);
    await bridge.release();
    expect(runner.calls.last, 'release:7');
  });

  test('does not treat stream-record without a native ABI as supported',
      () async {
    final bridge = OhosMpvRecordingBridge(
      generation: 8,
      commands: _Runner(),
      events: const Stream.empty(),
    );

    final capabilities = await bridge.recordingCapabilities();

    expect(capabilities.supported, isFalse);
    expect(capabilities.reason, contains('Native'));
  });
}
