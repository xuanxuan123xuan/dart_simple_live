import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_tv_app/widgets/tv_danmaku_burst_scheduler.dart';

/// 手动驱动的帧调度器，避免测试依赖真实帧。
class _ManualFrames {
  final List<void Function()> _callbacks = [];

  int get scheduledCount => _callbacks.length;

  void schedule(void Function() callback) {
    _callbacks.add(callback);
  }

  void runFrame() {
    final pending = List<void Function()>.of(_callbacks);
    _callbacks.clear();
    for (final callback in pending) {
      callback();
    }
  }
}

DanmakuContentItem _item(String text) => DanmakuContentItem(text);

void main() {
  group('TvDanmakuBurstScheduler', () {
    test('smooth mode batches danmaku per frame', () {
      final frames = _ManualFrames();
      final flushed = <List<DanmakuContentItem>>[];
      final scheduler = TvDanmakuBurstScheduler(
        onFlush: flushed.add,
        smooth: true,
        maxPerFrame: 2,
        scheduleFrame: frames.schedule,
      );

      for (var i = 0; i < 5; i++) {
        scheduler.enqueue(_item('弹幕$i'));
      }

      expect(flushed, isEmpty);
      expect(scheduler.pendingCount, 5);
      expect(frames.scheduledCount, 1);

      frames.runFrame();
      expect(flushed, hasLength(1));
      expect(flushed.first.map((e) => e.text), ['弹幕0', '弹幕1']);
      expect(scheduler.pendingCount, 3);

      frames.runFrame();
      expect(flushed, hasLength(2));
      expect(flushed.last.map((e) => e.text), ['弹幕2', '弹幕3']);

      frames.runFrame();
      expect(flushed, hasLength(3));
      expect(flushed.last.map((e) => e.text), ['弹幕4']);
      expect(scheduler.pendingCount, 0);
    });

    test('real time mode flushes immediately without waiting for a frame', () {
      final frames = _ManualFrames();
      final flushed = <List<DanmakuContentItem>>[];
      final scheduler = TvDanmakuBurstScheduler(
        onFlush: flushed.add,
        smooth: false,
        scheduleFrame: frames.schedule,
      );

      scheduler.enqueue(_item('实时弹幕'));

      expect(flushed, hasLength(1));
      expect(flushed.single.single.text, '实时弹幕');
      expect(frames.scheduledCount, 0);
      expect(scheduler.pendingCount, 0);
    });

    test('switching to real time flushes the backlog at once', () {
      final frames = _ManualFrames();
      final flushed = <List<DanmakuContentItem>>[];
      final scheduler = TvDanmakuBurstScheduler(
        onFlush: flushed.add,
        smooth: true,
        scheduleFrame: frames.schedule,
      );

      scheduler.enqueue(_item('a'));
      scheduler.enqueue(_item('b'));
      expect(flushed, isEmpty);

      scheduler.setSmooth(false);

      expect(flushed, hasLength(1));
      expect(flushed.single.map((e) => e.text), ['a', 'b']);
      expect(scheduler.pendingCount, 0);
    });

    test('cleared queue is never rendered by the pending frame callback', () {
      final frames = _ManualFrames();
      final flushed = <List<DanmakuContentItem>>[];
      final scheduler = TvDanmakuBurstScheduler(
        onFlush: flushed.add,
        smooth: true,
        scheduleFrame: frames.schedule,
      );

      scheduler.enqueue(_item('旧房间弹幕'));
      scheduler.clear();
      frames.runFrame();

      expect(flushed, isEmpty);
      expect(scheduler.pendingCount, 0);

      scheduler.enqueue(_item('新房间弹幕'));
      frames.runFrame();
      expect(flushed, hasLength(1));
      expect(flushed.single.single.text, '新房间弹幕');
    });

    test('disposed scheduler drops everything', () {
      final frames = _ManualFrames();
      final flushed = <List<DanmakuContentItem>>[];
      final scheduler = TvDanmakuBurstScheduler(
        onFlush: flushed.add,
        smooth: true,
        scheduleFrame: frames.schedule,
      );

      scheduler.enqueue(_item('释放前'));
      scheduler.dispose();
      frames.runFrame();
      scheduler.enqueue(_item('释放后'));

      expect(flushed, isEmpty);
      expect(scheduler.pendingCount, 0);
    });
  });
}
