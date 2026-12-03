import 'dart:async';

import 'package:flutter/services.dart';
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
      {'generation': generation, 'active': false};
  @override
  Future<Map<String, dynamic>> capabilities({required int generation}) async =>
      {'streamRecord': true};
}

class _StaleStartRunner extends _Runner {
  @override
  Future<void> start({required int generation, required String path}) {
    return Future<void>.error(
      PlatformException(code: 'stale_player'),
    );
  }
}

class _TrailerErrorRunner extends _Runner {
  @override
  Future<Map<String, dynamic>> poll({required int generation}) async =>
      {'generation': generation, 'active': false, 'nativeError': 2};
}

class _BusyReleaseRunner extends _Runner {
  @override
  Future<void> release({required int generation}) {
    return Future<void>.error(
      PlatformException(code: 'recording_busy'),
    );
  }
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

  test('marks an expired generation request as failed', () async {
    final bridge = OhosMpvRecordingBridge(
      generation: 11,
      commands: _StaleStartRunner(),
      events: const Stream.empty(),
    );

    await expectLater(
      bridge.start('/tmp/stale.mkv'),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'stale_player',
        ),
      ),
    );
    expect(bridge.state, OhosMpvRecordingState.failed);
  });

  test('propagates recording_busy when native release refuses an active job',
      () async {
    final bridge = OhosMpvRecordingBridge(
      generation: 12,
      commands: _BusyReleaseRunner(),
      events: const Stream.empty(),
    );
    await bridge.start('/tmp/busy.mkv');
    await expectLater(
      bridge.release(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'recording_busy',
        ),
      ),
    );
    expect(bridge.state, OhosMpvRecordingState.failed);
  });

  test('a native trailer error is reported even before the event arrives', () async {
    final bridge = OhosMpvRecordingBridge(
      generation: 7,
      commands: _TrailerErrorRunner(),
      events: const Stream.empty(),
    );
    final source = OhosMpvRecordingSource(bridge: bridge);
    await source.start('/tmp/raw.mkv');
    await expectLater(source.stop(), throwsA(isA<OhosMpvRecordingException>()));
    expect(bridge.state, OhosMpvRecordingState.idle);
    await source.release();
    expect(bridge.state, OhosMpvRecordingState.released);
  });

  test('ignores recording events from another or missing generation', () async {
    Object? reported;
    final events = StreamController<Map<String, dynamic>>();
    addTearDown(events.close);
    final bridge = OhosMpvRecordingBridge(
      generation: 9,
      commands: _Runner(),
      events: events.stream,
      onError: (error, _) => reported = error,
    );
    await bridge.initialize();

    events.add({
      'kind': 'recording',
      'name': 'recording-error',
      'category': 'io',
      'code': -7,
      'text': 'wrong generation',
      'gen': 8,
    });
    events.add({
      'kind': 'recording',
      'name': 'recording-error',
      'category': 'io',
      'code': -7,
      'text': 'missing generation',
    });
    await Future<void>.delayed(Duration.zero);
    expect(reported, isNull);
    expect(bridge.state, OhosMpvRecordingState.idle);
  });

  test('parses native recording error fields for the active generation',
      () async {
    OhosMpvRecordingException? reported;
    final events = StreamController<Map<String, dynamic>>();
    addTearDown(events.close);
    final bridge = OhosMpvRecordingBridge(
      generation: 10,
      commands: _Runner(),
      events: events.stream,
      onError: (error, _) => reported = error as OhosMpvRecordingException,
    );
    await bridge.initialize();

    events.add({
      'kind': 'recording',
      'name': 'nativeRecordingError',
      'category': 'write',
      'code': -12,
      'text': 'partial media retained',
      'gen': 10,
    });
    await Future<void>.delayed(Duration.zero);

    expect(bridge.state, OhosMpvRecordingState.failed);
    expect(reported?.code, 'native_recording_failed');
    expect(reported?.message, contains('write'));
    expect(reported?.message, contains('code=-12'));
    expect(reported?.message, contains('partial media retained'));
  });
}
