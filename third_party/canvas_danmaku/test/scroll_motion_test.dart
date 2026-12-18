import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'scrolling crosses the midpoint without rebuilding or jumping on resume',
      (tester) async {
    late DanmakuController controller;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: DanmakuScreen(
        option: DanmakuOption(duration: 4),
        createdController: (value) => controller = value,
      ),
    ));
    ScrollDanmakuPainter painter() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((widget) => widget.painter)
        .whereType<ScrollDanmakuPainter>()
        .single;

    controller.addDanmaku(DanmakuContentItem('hello'));
    await tester.pump();
    final original = painter();
    final item = original.scrollDanmakuItems.single;
    final start = item.xPosition;
    final distance = start + item.width;
    for (var i = 1; i <= 5; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      expect(painter(), same(original));
      expect(item.xPosition, closeTo(start - distance * i / 8, 0.001));
    }
    controller.pause();
    final pausedX = item.xPosition;
    await tester.pump(const Duration(seconds: 2));
    expect(item.xPosition, pausedX);
    controller.resume();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(item.xPosition, closeTo(pausedX - distance / 8, 0.001));

    controller.clear();
    controller.addDanmaku(DanmakuContentItem('next'));
    await tester.pump();
    final next = painter().scrollDanmakuItems.single;
    expect(next.xPosition, start);
    await tester.pump(const Duration(milliseconds: 500));
    expect(next.xPosition, closeTo(start - (start + next.width) / 8, 0.001));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });
}
