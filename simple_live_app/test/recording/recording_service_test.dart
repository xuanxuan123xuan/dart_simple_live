import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/recording/recording_backend.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:simple_live_app/services/recording/recording_service.dart';

class _Source implements RecordingSource, RecordingSourceLifetime {
  const _Source();
  static var stopCalls = 0;
  static var releaseCalls = 0;
  @override
  Future<void> start(String path) => File(path).writeAsBytes([1, 2, 3]);
  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<Duration> mediaPosition() async => const Duration(seconds: 1);
  @override
  Future<RecordingTimeline?> timeline() async => const RecordingTimeline(
        mediaStart: Duration.zero,
        confirmed: true,
      );

  @override
  Future<void> release() async {
    releaseCalls++;
  }
}

class _MkvSource extends _Source {
  const _MkvSource();

  @override
  Future<RecordingTimeline?> timeline() async => null;

  @override
  Future<void> start(String path) async {
    final ticks = ByteData(8)..setFloat64(0, 32500);
    await File(path).writeAsBytes([
      0x1a, 0x45, 0xdf, 0xa3, 0x80, // EBML
      0x18, 0x53, 0x80, 0x67, 0xff, // Segment of unknown size
      0x15, 0x49, 0xa9, 0x66, 0x92, // Info
      0x44, 0x89, 0x88, ...ticks.buffer.asUint8List(),
      0x2a, 0xd7, 0xb1, 0x83, 0x1e, 0x84, 0x80, // 2 ms per tick
    ]);
  }
}

class _Backend implements RecordingBackend {
  const _Backend();
  @override
  Future<RecordingMediaInfo> probe(String path) async =>
      const RecordingMediaInfo(
        duration: Duration(seconds: 1),
        width: 16,
        height: 16,
        videoCodec: 'h264',
        audioCodec: 'aac',
      );
  @override
  Future<void> remux(String input, String output,
      {Duration? duration, Duration start = Duration.zero}) async {
    await File(input).copy(output);
  }

  @override
  Future<void> transcode(String input, String output) => remux(input, output);
  @override
  Future<void> burn(
      RecordingSession session, String output, bool Function() cancelled,
      {void Function(double progress)? onProgress}) async {
    await remux(session.rawPath, output);
    onProgress?.call(1);
  }

  @override
  Future<void> cancel() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('OHOS saves MKV duration, repairs legacy times and releases readers',
      () async {
    final root =
        await Directory.systemTemp.createTemp('simple-live-recording-');
    final service = RecordingService(directoryWatchingSupported: () => false);
    addTearDown(() async {
      await service.shutdown();
      await root.delete(recursive: true);
    });
    await service.initialize(root.path);
    await service.start(const RecordingStartRequest(
      roomId: 'room',
      roomTitle: '测试房间',
      platform: 'test',
      mode: RecordingMode.videoOnly,
      source: _MkvSource(),
    ));
    final session = service.activeSession!;
    await service.stop();
    expect(session.status, RecordingStatus.complete);
    expect(session.durationMs, 65000);
    expect(session.outputPath, session.rawPath);
    expect(await File('${session.directory}/frames.jsonl').exists(), isFalse);
    final manifest = File('${session.directory}/session.json');
    final saved = jsonDecode(await manifest.readAsString()) as Map;
    expect(saved['durationMs'], 65000);
    saved['durationMs'] = 1;
    await manifest.writeAsString(jsonEncode(saved));
    await service.scan();
    expect(service.sessions.single.durationMs, 65000);
    await service.withSessionFiles(session.id, (_) async {
      await expectLater(service.deleteSession(session.id), throwsStateError);
      await expectLater(service.exportSession(session.id), throwsStateError);
    });
    await service.deleteSession(session.id);
    expect(service.sessions, isEmpty);
    expect(await Directory(session.directory).exists(), isFalse);
  });

  test('incomplete MKV uses the last raw write instead of the scan time',
      () async {
    final root =
        await Directory.systemTemp.createTemp('simple-live-recording-');
    addTearDown(() => root.delete(recursive: true));
    final file = await File('${root.path}/raw.mkv').writeAsBytes([0x18, 0x53]);
    final start = DateTime.utc(2026, 1, 1);
    await file.setLastModified(start.add(const Duration(seconds: 42)));
    final media =
        await const OhosRecordingBackend().probe(file.path, startedAt: start);
    expect(media.duration, const Duration(seconds: 42));
  });

  test('initializes recordings when directory watching is unsupported',
      () async {
    final root =
        await Directory.systemTemp.createTemp('simple-live-recording-');
    var watcherCalls = 0;
    final service = RecordingService(
      directoryWatchingSupported: () => false,
      directoryWatcher: (_) {
        watcherCalls++;
        throw StateError('Directory watching should have been skipped');
      },
    );
    addTearDown(() async {
      await service.shutdown();
      await root.delete(recursive: true);
    });

    await service.initialize(root.path);

    expect(service.directoryPath, root.path);
    expect(watcherCalls, 0);
  });

  test('initializes recordings when the directory watcher throws', () async {
    final root =
        await Directory.systemTemp.createTemp('simple-live-recording-');
    final service = RecordingService(
      directoryWatchingSupported: () => true,
      directoryWatcher: (_) => throw FileSystemException(
        'File system watching is not supported on this platform',
      ),
    );
    addTearDown(() async {
      await service.shutdown();
      await root.delete(recursive: true);
    });

    await service.initialize(root.path);

    expect(service.directoryPath, root.path);
  });

  test('service persists a session and serializes file actions', () async {
    _Source.stopCalls = 0;
    _Source.releaseCalls = 0;
    final root =
        await Directory.systemTemp.createTemp('simple-live-recording-');
    final service = RecordingService(backend: const _Backend());
    addTearDown(() async {
      await service.shutdown();
      await root.delete(recursive: true);
    });
    await service.initialize(root.path);
    await service.start(const RecordingStartRequest(
      roomId: 'room',
      roomTitle: '测试房间',
      platform: 'test',
      mode: RecordingMode.videoOnly,
      source: _Source(),
    ));
    final id = service.activeSession!.id;
    await service.stop();
    for (var attempt = 0; attempt < 20; attempt++) {
      if (service.sessions.single.status != RecordingStatus.exporting &&
          service.sessions.single.status != RecordingStatus.queued) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(service.sessions.single.id, id);
    expect(await File(service.sessions.single.rawPath).exists(), isTrue);
    expect(_Source.stopCalls, 1);
    expect(_Source.releaseCalls, 1);
    await service.withSessionFiles(id, (session) async {
      expect(session.id, id);
    });
  });
}
