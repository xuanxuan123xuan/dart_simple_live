import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/recording/live_stream_recording.dart';

void main() {
  late Directory directory;
  late HttpServer server;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('live-recording-test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() async {
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  LiveStreamRecording start({void Function()? onStarted}) {
    return LiveStreamRecording(
      source: Uri.parse('http://127.0.0.1:${server.port}/live'),
      directory: directory,
      roomName: '直播/测试',
      headers: const {'Referer': 'https://example.test/room'},
      onStarted: onStarted ?? () {},
    );
  }

  test('stops an active FLV stream and drops an incomplete tag', () async {
    final nextTag = Completer<void>();
    final releaseResponse = Completer<void>();
    final started = Completer<void>();
    addTearDown(() => releaseResponse.complete());
    final valid = [..._flvHeader, ..._flvTag];
    server.listen((request) async {
      expect(request.headers.value('Referer'), 'https://example.test/room');
      request.response.bufferOutput = false;
      request.response.add(valid.take(6).toList());
      await request.response.flush();
      request.response.add(valid.skip(6).toList());
      request.response.add(_flvTag.take(12).toList());
      await request.response.flush();
      nextTag.complete();
      await releaseResponse.future;
      await request.response.close();
    });

    final recording = start(onStarted: started.complete);
    await Future.wait([started.future, nextTag.future]);
    final result = await recording.stop().timeout(const Duration(seconds: 3));
    expect(result.reason, LiveRecordingEnd.stopped);
    expect(result.file!.path, endsWith('_直播_测试.flv'));
    expect(await result.file!.readAsBytes(), valid);
    expect(await directory.list().length, 1);
  });

  test('follows HLS redirects and writes each live segment once', () async {
    final requests = <String>[];
    var polls = 0;
    server.listen((request) async {
      final path = request.uri.path;
      requests.add(path);
      final response = request.response;
      switch (path) {
        case '/live':
          await response.redirect(Uri.parse('/manifest/master.m3u8'));
          return;
        case '/manifest/master.m3u8':
          response.write('''#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="external",NAME="External",URI="audio.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="embedded",NAME="Embedded"
#EXT-X-STREAM-INF:BANDWIDTH=6000000,AUDIO="external"
external.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=4000000,AUDIO="embedded"
media.m3u8
''');
        case '/manifest/media.m3u8':
          polls++;
          response.write('''#EXTM3U
#EXT-X-TARGETDURATION:1
#EXT-X-MEDIA-SEQUENCE:10
#EXTINF:1,
10.ts
#EXTINF:1,
11.ts
''');
          if (polls > 1) {
            response.write('#EXTINF:1,\n12.ts\n#EXT-X-ENDLIST\n');
          }
        case '/manifest/11.ts':
          response.add(_tsPacket(11));
        case '/manifest/12.ts':
          response.add(_tsPacket(12));
        default:
          response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });

    final result = await start().completed;
    expect(result.reason, LiveRecordingEnd.ended);
    expect(result.file!.path, endsWith('.ts'));
    expect(
        await result.file!.readAsBytes(), [..._tsPacket(11), ..._tsPacket(12)]);
    expect(requests, [
      '/live',
      '/manifest/master.m3u8',
      '/manifest/media.m3u8',
      '/manifest/11.ts',
      '/manifest/media.m3u8',
      '/manifest/12.ts',
    ]);
  });

  test('keeps complete MP4 fragments if a later one is truncated', () async {
    final initialization = [..._box('ftyp'), ..._box('moov')];
    final fragment = [..._box('moof'), ..._box('mdat')];
    server.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/live':
          response.write('''#EXTM3U
#EXT-X-TARGETDURATION:2
#EXT-X-MAP:URI="init.mp4"
#EXTINF:2,
first.m4s
#EXTINF:2,
broken.m4s
#EXT-X-ENDLIST
''');
        case '/init.mp4':
          response.add(initialization);
        case '/first.m4s':
          response.add(fragment);
        case '/broken.m4s':
          response.add(fragment.take(fragment.length - 1).toList());
      }
      await response.close();
    });

    final result = await start().completed;
    expect(result.reason, LiveRecordingEnd.interrupted);
    expect(result.file!.path, endsWith('.mp4'));
    expect(await result.file!.readAsBytes(), [...initialization, ...fragment]);
  });

  test('does not leave an empty recording for an encrypted playlist', () async {
    server.listen((request) async {
      request.response.write('''#EXTM3U
#EXT-X-TARGETDURATION:2
#EXT-X-KEY:METHOD=AES-128,URI="key"
#EXTINF:2,
protected.ts
''');
      await request.response.close();
    });

    final result = await start().completed;
    expect(result, (file: null, reason: LiveRecordingEnd.unsupported));
    expect(await directory.list().isEmpty, isTrue);
  });
}

const _flvHeader = [0x46, 0x4c, 0x56, 1, 1, 0, 0, 0, 9, 0, 0, 0, 0];
const _flvTag = [9, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0x17, 1, 0, 0, 0, 13];

List<int> _tsPacket(int marker) => [0x47, ...List.filled(187, marker)];

List<int> _box(String type) => [
      ...(ByteData(4)..setUint32(0, 9)).buffer.asUint8List(),
      ...type.codeUnits,
      0
    ];
