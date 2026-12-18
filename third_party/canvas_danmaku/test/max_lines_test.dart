import 'dart:math' as math;

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:canvas_danmaku/static_danmaku_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double trackHeight(DanmakuOption option) {
  final text = TextPainter(
    text: TextSpan(
      text: '弹幕',
      style:
          TextStyle(fontSize: option.fontSize, fontFamily: option.fontFamily),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  return math.max(text.height, option.fontSize * option.emojiScale) *
      option.lineHeight.clamp(1, 3);
}

class Harness {
  final WidgetTester tester;
  late DanmakuController controller;
  Harness(this.tester);

  Future<void> mount(DanmakuOption option, {double height = 400}) async {
    await tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 600,
          height: height,
          child: DanmakuScreen(
            option: option,
            createdController: (value) => controller = value,
          ),
        ),
      ),
    ));
  }

  ScrollDanmakuPainter get scroll => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((widget) => widget.painter)
      .whereType<ScrollDanmakuPainter>()
      .single;

  StaticDanmakuPainter get fixed => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((widget) => widget.painter)
      .whereType<StaticDanmakuPainter>()
      .single;

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('maxVisibleCount defaults to unlimited and is preserved by copyWith',
      () {
    final option = DanmakuOption();
    expect(option.maxVisibleCount, 0);
    expect(option.copyWith(maxVisibleCount: 2).copyWith().maxVisibleCount, 2);
    expect(
        option
            .copyWith(maxVisibleCount: 2)
            .copyWith(maxVisibleCount: 0)
            .maxVisibleCount,
        0);
  });

  testWidgets('scroll limit applies before layout and counts actual placements',
      (tester) async {
    final harness = Harness(tester);
    final option = DanmakuOption(area: 0.8, massiveMode: true);
    await harness.mount(option);
    harness.controller.addDanmaku(DanmakuContentItem('first'));
    // Change only the visibility limit through a widget update.
    await harness.mount(option.copyWith(maxVisibleCount: 1));
    harness.controller.addDanmaku(_MustNotLayout());
    harness.controller.addDanmaku(
      DanmakuContentItem('top', type: DanmakuItemType.top),
    );
    await tester.pump();
    final items = harness.scroll.scrollDanmakuItems;
    expect(items, hasLength(1));
    expect(harness.fixed.topDanmakuItems, hasLength(1));

    // Simulate the last painted position before the 100 ms cleanup.
    items.single.xPosition = -items.single.width - 1;
    harness.controller.addDanmaku(DanmakuContentItem('replacement'));
    harness.controller.addDanmaku(_MustNotLayout());
    expect(items.map((item) => item.content.text), ['first', 'replacement']);
    harness.controller.addDanmaku(DanmakuContentItem('mine', selfSend: true));
    expect(items.last.content.text, 'mine');
    await harness.dispose();
  });

  testWidgets('a forced item blocks its track and clearing removes the index',
      (tester) async {
    final harness = Harness(tester);
    final option = DanmakuOption(area: 0.8);
    await harness.mount(option, height: trackHeight(option) * 1.5);
    harness.controller.addDanmaku(DanmakuContentItem('first'));
    harness.controller.addDanmaku(DanmakuContentItem('forced', selfSend: true));
    final items = harness.scroll.scrollDanmakuItems;
    expect(items, hasLength(2));
    items.first.xPosition = -items.first.width - 1;
    harness.controller.addDanmaku(DanmakuContentItem('blocked'));
    expect(items, hasLength(2));

    harness.controller.updateOption(option.copyWith(hideScroll: true));
    harness.controller.updateOption(option);
    harness.controller.addDanmaku(DanmakuContentItem('after hide'));
    expect(items.single.content.text, 'after hide');
    harness.controller.clear();
    harness.controller.addDanmaku(DanmakuContentItem('after clear'));
    expect(items.single.content.text, 'after clear');
    await harness.dispose();
  });

}

class _MustNotLayout extends DanmakuContentItem {
  _MustNotLayout() : super('rejected');

  @override
  String get text => throw StateError('A capped item must skip layout');
}
