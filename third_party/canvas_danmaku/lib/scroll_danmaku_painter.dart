import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'models/danmaku_item.dart';
import '/utils/utils.dart';

class ScrollDanmakuPainter extends CustomPainter {
  final List<DanmakuItem> scrollDanmakuItems;
  final double fontSize;
  final int fontWeight;
  final String? fontFamily;
  final double emojiScale;
  final bool showStroke;
  final Map<String, ui.Image> emojiImageCache;

  final Paint selfSendPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..color = Colors.green;

  ScrollDanmakuPainter(
    this.scrollDanmakuItems,
    this.fontSize,
    this.fontWeight,
    this.fontFamily,
    this.emojiScale,
    this.showStroke,
    this.emojiImageCache, {
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    for (final item in scrollDanmakuItems) {
      if (item.xPosition < -item.width || item.xPosition > size.width) {
        continue;
      }

      item.paragraph ??= Utils.generateParagraph(
        item.content,
        item.width,
        fontSize,
        fontWeight,
        emojiScale,
        fontFamily,
      );

      if (showStroke) {
        item.strokeParagraph ??= Utils.generateStrokeParagraph(
          item.content,
          item.width,
          fontSize,
          fontWeight,
          emojiScale,
          fontFamily,
        );
        if (item.strokeParagraph != null) {
          canvas.drawParagraph(
            item.strokeParagraph!,
            Offset(item.xPosition, item.yPosition),
          );
        }
      }

      if (item.content.selfSend) {
        canvas.drawRect(
          Offset(item.xPosition, item.yPosition).translate(-2, 2) &
              (Size(item.width, item.height) + const Offset(4, 0)),
          selfSendPaint,
        );
      }

      final offset = Offset(item.xPosition, item.yPosition);
      canvas.drawParagraph(item.paragraph!, offset);
      Utils.drawEmojiImages(
        canvas,
        item.paragraph!,
        item.content,
        offset,
        emojiImageCache,
        fontSize,
        fontWeight,
        emojiScale,
        fontFamily,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return true;
  }
}
