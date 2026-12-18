import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/danmaku_flow.dart';

void main() {
  test('density samples evenly and keeps isolated messages', () {
    for (final density in [10, 20, 30, 50, 75, 100]) {
      final limiter = DanmakuFlowLimiter();
      bool accept(int ms) => limiter.allow(
            density: density,
            maxPerSecond: 0,
            elapsedMs: ms,
          );
      expect(List.generate(100, accept).where((v) => v), hasLength(density));
      expect(accept(1100), isTrue);
      expect(accept(2100), isTrue);
    }
  });

  test('sliding window, per-room reset and unlimited legacy defaults', () {
    final limiter = DanmakuFlowLimiter();
    bool accept(int ms, {int limit = 2}) => limiter.allow(
          density: 100,
          maxPerSecond: limit,
          elapsedMs: ms,
        );
    expect(accept(800), isTrue);
    expect(accept(950), isTrue);
    expect(accept(1001), isFalse);
    expect(accept(1800), isTrue);
    expect(accept(1801), isFalse);
    limiter.reset();
    expect(accept(1802), isTrue);
    for (var i = 0; i < 1000; i++) {
      expect(accept(1802, limit: 0), isTrue);
    }
  });

  testWidgets(
      'burst limits only overlay and publishes one chat update per frame',
      (tester) async {
    final limiter = DanmakuFlowLimiter();
    var scrolls = 0;
    var updates = 0;
    final chat =
        FrameChatBuffer<int>(capacity: 500, onAfterLayout: () => scrolls++);
    final sub = chat.listen((_) => updates++);
    final overlay = <int>[];
    for (var i = 0; i < 100; i++) {
      chat.enqueue(i);
      if (limiter.allow(density: 30, maxPerSecond: 6, elapsedMs: i)) {
        overlay.add(i);
      }
    }
    expect(overlay, hasLength(6));
    expect(chat, isEmpty);
    await tester.pump();
    expect(chat, orderedEquals(List.generate(100, (i) => i)));
    expect(updates, 1);
    expect(scrolls, 1);
    for (var i = 100; i < 1200; i++) {
      chat.enqueue(i);
    }
    await tester.pump();
    expect(chat, orderedEquals(List.generate(500, (i) => 700 + i)));
    expect(updates, 2);
    expect(scrolls, 2);
    await sub.cancel();
  });

  testWidgets('a room change discards the pending frame and stale scrolls',
      (tester) async {
    var scrolls = 0;
    final chat =
        FrameChatBuffer<int>(capacity: 3, onAfterLayout: () => scrolls++);
    chat.enqueue(1);
    chat.clear();
    await tester.pump();
    expect(chat, isEmpty);
    chat.enqueue(2);
    tester.binding.scheduleFrameCallback((_) => chat.cancelPending());
    await tester.pump();
    expect(chat, [2]);
    expect(scrolls, 0);
    chat.enqueue(3);
    await tester.pump();
    expect(scrolls, 1);
  });
}
