import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:canvas_danmaku/danmaku_capture_painter.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('only recording adds a second observer to scrolling danmaku',
      (tester) async {
    final observer = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is DanmakuCapturePainter,
    );
    final capture = DanmakuCaptureController(onFrame: (_) {});
    addTearDown(capture.dispose);
    late DanmakuController controller;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: DanmakuScreen(
        createdController: (value) => controller = value,
        option: DanmakuOption(),
        captureController: capture,
      ),
    ));
    expect(observer, findsNothing);
    capture.enabled = true;
    await tester.pump();
    expect(observer, findsOneWidget);
    capture.enabled = false;
    await tester.pump();
    expect(observer, findsNothing);
    controller.addDanmaku(DanmakuContentItem('滚动弹幕'));
    await tester.pump();
    final item = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((widget) => widget.painter)
        .whereType<ScrollDanmakuPainter>()
        .single
        .scrollDanmakuItems
        .single;
    final start = item.xPosition;
    await tester.pump(const Duration(milliseconds: 16));
    expect(item.xPosition, lessThan(start));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('danmaku only schedules animation frames while active', (
    tester,
  ) async {
    late DanmakuController controller;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 200,
          child: DanmakuScreen(
            createdController: (value) => controller = value,
            option: DanmakuOption(safeArea: false),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);

    controller.addDanmaku(DanmakuContentItem('第一条弹幕'));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    controller.pause();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);

    controller.resume();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    controller.clear();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);

    controller.addDanmaku(DanmakuContentItem('恢复后弹幕'));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.transientCallbackCount, 0);
  });
}
