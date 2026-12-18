import 'dart:ui' as ui;

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:canvas_danmaku/danmaku_capture_painter.dart';
import 'package:canvas_danmaku/danmaku_emoji_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bounds loads and queue, deduplicates URLs and backs off after errors',
      () async {
    final streams = <String, ImageStreamCompleter>{};
    final cache = DanmakuEmojiCache(
      onChanged: () => fail('No image was delivered'),
      resolve: (url) {
        expect(streams, isNot(contains(url)));
        final completer = _TestImageStreamCompleter();
        streams[url] = completer;
        return ImageStream()..setCompleter(completer);
      },
    );
    cache.precache([
      'first',
      'first',
      ...List.generate(100, (i) => 'emoji-$i'),
    ]);
    await Future<void>.value();
    expect(streams.keys, ['first', 'emoji-0', 'emoji-1', 'emoji-2']);

    void failLoads() {
      for (final stream
          in streams.values.where((stream) => stream.hasListeners)) {
        stream.reportError(exception: StateError('load failed'), silent: true);
      }
    }

    while (streams.values.any((stream) => stream.hasListeners)) {
      failLoads();
      await Future<void>.value();
    }
    expect(streams, hasLength(64));
    cache.precache(['first']);
    await Future<void>.value();
    expect(streams, hasLength(64));

    cache.precache(['in-flight']);
    await Future<void>.value();
    expect(streams['in-flight']!.hasListeners, isTrue);
    cache.dispose();
    expect(streams['in-flight']!.hasListeners, isFalse);
  });

  test('eviction and disposal release owned image handles', () async {
    final original = _emojiImage();
    final cache = DanmakuEmojiCache(
      onChanged: () {},
      resolve: (_) => _loadedStream(original),
    );
    for (var i = 0; i < 128; i++) {
      cache.precache(['emoji-$i']);
      await Future<void>.value();
    }
    final retained = cache.images['emoji-0']!;
    final evicted = cache.images['emoji-1']!;
    cache.precache(['emoji-0', 'new']);
    await Future<void>.value();
    expect(cache.images, hasLength(128));
    expect(cache.images['emoji-0'], same(retained));
    expect(cache.images, isNot(contains('emoji-1')));
    expect(evicted.debugDisposed, isTrue);
    cache.dispose();
    expect(retained.debugDisposed, isTrue);
    expect(original.debugDisposed, isFalse);
    original.dispose();
  });

  test('capture encodes the loaded emoji after the cache is disposed',
      () async {
    final original = _emojiImage();
    const url = 'asset://emoji.png';
    final cache = DanmakuEmojiCache(
      onChanged: () {},
      resolve: (_) => _loadedStream(original),
    );
    cache.precache([url]);
    await Future<void>.value();
    final frames = <DanmakuCaptureFrame>[];
    final errors = <Object>[];
    final capture = DanmakuCaptureController(
      onFrame: frames.add,
      onError: (error, _) => errors.add(error),
    )..enabled = true;
    final painter = DanmakuCapturePainter(
      repaint: capture,
      scrollItems: [
        DanmakuItem(
          content: DanmakuContentItem('', imageUrls: const [url]),
          creationTime: 0,
          height: 24,
          width: 24,
        ),
      ],
      topItems: [],
      bottomItems: [],
      specialItems: [],
      controller: capture,
      tick: () => 0,
      fontSize: 16,
      fontWeight: 4,
      fontFamily: null,
      emojiScale: 1.25,
      showStroke: false,
      opacity: 1,
      emojiImageCache: cache.images,
    );
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), const Size(100, 60));
    recorder.endRecording().dispose();
    cache.dispose();
    original.dispose();
    await capture.flush();
    expect(errors, isEmpty);
    final sprite = frames.single.sprites.single;
    final codec = await ui.instantiateImageCodec(sprite.pngBytes);
    final decoded = (await codec.getNextFrame()).image;
    final pixels = (await decoded.toByteData())!;
    expect(pixels.getUint32((14 * decoded.width + 14) * 4), 0xffff00ff);
    decoded.dispose();
    codec.dispose();
    capture.dispose();
  });
}

ImageStream _loadedStream(ui.Image original) {
  final completer = _TestImageStreamCompleter()..complete(original.clone());
  return ImageStream()..setCompleter(completer);
}

class _TestImageStreamCompleter extends ImageStreamCompleter {
  void complete(ui.Image image) => setImage(ImageInfo(image: image));
}

ui.Image _emojiImage() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xffffff00), BlendMode.src);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(4, 4);
  picture.dispose();
  return image;
}
