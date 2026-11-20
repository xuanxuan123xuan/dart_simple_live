import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/utils/tv_danmaku_content.dart';

const _emojiUrl = 'asset://assets/images/douyin_emoji/weixiao.png';

LiveMessage _message({
  List<LiveMessageSpan>? spans,
  List<String>? imageUrls,
  String text = '前[微笑]后',
  LiveMessageColor? color,
}) {
  return LiveMessage(
    type: LiveMessageType.chat,
    userName: 'tester',
    message: text,
    color: color ?? LiveMessageColor(10, 20, 30),
    imageUrls: imageUrls,
    spans: spans,
  );
}

void main() {
  group('buildTvDanmakuContentItem', () {
    test('keeps text, color and the exact text/image order', () {
      final item = buildTvDanmakuContentItem(
        _message(
          spans: const [
            LiveMessageSpan.text('前'),
            LiveMessageSpan.image(_emojiUrl, fallbackText: '[微笑]'),
            LiveMessageSpan.text('后'),
          ],
        ),
        renderEmoji: true,
      );

      expect(item.text, '前[微笑]后');
      expect(item.color, const Color.fromARGB(255, 10, 20, 30));
      expect(item.imageUrls, isNull);

      final parts = item.parts;
      expect(parts, isNotNull);
      expect(parts, hasLength(3));
      expect(parts![0].isText, isTrue);
      expect(parts[0].text, '前');
      expect(parts[1].isImage, isTrue);
      expect(parts[1].imageUrl, _emojiUrl);
      expect(parts[1].fallbackText, '[微笑]');
      expect(parts[2].isText, isTrue);
      expect(parts[2].text, '后');
    });

    test('keeps repeated emoji instead of de-duplicating them', () {
      final item = buildTvDanmakuContentItem(
        _message(
          spans: const [
            LiveMessageSpan.image(_emojiUrl, fallbackText: '[微笑]'),
            LiveMessageSpan.image(_emojiUrl, fallbackText: '[微笑]'),
          ],
        ),
        renderEmoji: true,
      );

      final parts = item.parts;
      expect(parts, hasLength(2));
      expect(parts![0].imageUrl, _emojiUrl);
      expect(parts[1].imageUrl, _emojiUrl);
    });

    test('falls back to imageUrls when spans are empty', () {
      final item = buildTvDanmakuContentItem(
        _message(
          spans: const [],
          imageUrls: const [_emojiUrl],
        ),
        renderEmoji: true,
      );

      expect(item.parts, isNull);
      expect(item.imageUrls, const [_emojiUrl]);
    });

    test('does not carry image data when emoji rendering is off', () {
      final item = buildTvDanmakuContentItem(
        _message(
          spans: const [
            LiveMessageSpan.text('前'),
            LiveMessageSpan.image(_emojiUrl, fallbackText: '[微笑]'),
          ],
          imageUrls: const [_emojiUrl],
        ),
        renderEmoji: false,
      );

      expect(item.parts, isNull);
      expect(item.imageUrls, isNull);
      expect(item.text, '前[微笑]后');
    });

    test('keeps the fallback text when the image url is missing', () {
      final item = buildTvDanmakuContentItem(
        _message(
          spans: const [
            LiveMessageSpan.text('前'),
            LiveMessageSpan.image('', fallbackText: '[微笑]'),
            LiveMessageSpan.image('   ', fallbackText: '[大哭]'),
          ],
        ),
        renderEmoji: true,
      );

      final parts = item.parts;
      expect(parts, hasLength(3));
      expect(parts![1].isText, isTrue);
      expect(parts[1].text, '[微笑]');
      expect(parts[2].isText, isTrue);
      expect(parts[2].text, '[大哭]');
      expect(parts.where((part) => part.isImage), isEmpty);
    });
  });
}
