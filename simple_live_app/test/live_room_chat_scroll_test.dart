import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/live_room_chat_scroll_policy.dart';

void main() {
  testWidgets('连续弹幕不唤醒滚动条，也不阻止手动滑动后的淡出', (tester) async {
    final controller = ChatScrollController();
    final count = ValueNotifier(50);
    addTearDown(controller.dispose);
    addTearDown(count.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: RawScrollbar(
          controller: controller,
          notificationPredicate: (notification) =>
              notification.depth == 0 && !controller.followingMessages,
          child: ValueListenableBuilder<int>(
            valueListenable: count,
            builder: (_, length, __) => ListView.builder(
              controller: controller,
              itemCount: length,
              itemExtent: 40,
              itemBuilder: (_, i) => Text('弹幕 $i'),
            ),
          ),
        ),
      ),
    );

    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.foregroundPainter)
        .whereType<ScrollbarPainter>()
        .single;
    final opacity = painter.fadeoutOpacityAnimation;

    Future<void> appendMessages() async {
      for (var i = 0; i < 16; i++) {
        count.value++;
        await tester.pump();
        controller.jumpToLatest();
        await tester.pump(const Duration(milliseconds: 100));
        expect(controller.position.extentAfter, 0);
      }
    }

    controller.jumpToLatest();
    await tester.pumpAndSettle();
    await appendMessages();
    expect(opacity.value, 0);

    await tester.drag(find.byType(ListView), const Offset(0, 160));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.position.extentAfter, greaterThan(0));
    expect(opacity.value, greaterThan(0));

    await tester.drag(find.byType(ListView), const Offset(0, -160));
    await appendMessages();
    expect(opacity.value, 0);
  });
}
