import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:flutter/scheduler.dart';

/// 每帧最多向画布提交的弹幕条数。
const int kTvDanmakuMaxPerFrame = 8;

/// 帧调度函数，默认排到下一帧；测试可注入自己的实现。
typedef TvDanmakuFrameScheduler = void Function(VoidCallback callback);

/// 把密集弹幕按帧分批送进画布，避免一帧内同步排版大量图片表情造成掉帧。
///
/// 平滑模式（[smooth]）下弹幕先入队，每帧最多提交 [maxPerFrame] 条；
/// 实时模式下直接提交，保持与关闭平滑时一致的手感。
class TvDanmakuBurstScheduler {
  TvDanmakuBurstScheduler({
    required this.onFlush,
    bool smooth = true,
    this.maxPerFrame = kTvDanmakuMaxPerFrame,
    TvDanmakuFrameScheduler? scheduleFrame,
  })  : _smooth = smooth,
        _scheduleFrame = scheduleFrame ?? scheduleOnNextFrame;

  /// 真正把一批弹幕写入画布的回调。
  final void Function(List<DanmakuContentItem> items) onFlush;

  final int maxPerFrame;

  final TvDanmakuFrameScheduler _scheduleFrame;

  final List<DanmakuContentItem> _pending = [];

  bool _smooth;
  bool _frameScheduled = false;
  bool _disposed = false;

  /// 每次 [clear] 递增，用于丢弃已经排队但属于旧队列的帧回调。
  int _epoch = 0;

  bool get smooth => _smooth;

  /// 仍在等待发送的弹幕条数。
  int get pendingCount => _pending.length;

  /// 切换平滑/实时模式。切到实时模式时立即清空积压。
  void setSmooth(bool value) {
    if (_smooth == value) {
      return;
    }
    _smooth = value;
    if (!_smooth) {
      _flushAll();
    }
  }

  /// 加入一条待渲染弹幕。
  void enqueue(DanmakuContentItem item) {
    if (_disposed) {
      return;
    }
    if (!_smooth) {
      onFlush([item]);
      return;
    }
    _pending.add(item);
    _scheduleFlush();
  }

  /// 丢弃所有待发送弹幕，例如房间切换、停止或重连时。
  void clear() {
    _pending.clear();
    _frameScheduled = false;
    _epoch += 1;
  }

  void dispose() {
    _disposed = true;
    clear();
  }

  void _flushAll() {
    if (_pending.isEmpty) {
      return;
    }
    final batch = List<DanmakuContentItem>.of(_pending);
    _pending.clear();
    onFlush(batch);
  }

  void _scheduleFlush() {
    if (_frameScheduled || _disposed) {
      return;
    }
    _frameScheduled = true;
    final epoch = _epoch;
    _scheduleFrame(() => _onFrame(epoch));
  }

  void _onFrame(int epoch) {
    if (_disposed || epoch != _epoch) {
      return;
    }
    _frameScheduled = false;
    if (_pending.isEmpty) {
      return;
    }
    final count = _pending.length < maxPerFrame ? _pending.length : maxPerFrame;
    final batch = _pending.sublist(0, count);
    _pending.removeRange(0, count);
    onFlush(batch);
    if (_pending.isNotEmpty) {
      _scheduleFlush();
    }
  }

  /// 默认调度：排到下一帧，并保证确实会有一帧被绘制。
  static void scheduleOnNextFrame(VoidCallback callback) {
    final binding = SchedulerBinding.instance;
    binding.addPostFrameCallback((_) => callback());
    if (!binding.hasScheduledFrame) {
      binding.scheduleFrame();
    }
  }
}
