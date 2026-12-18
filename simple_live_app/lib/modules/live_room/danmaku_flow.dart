import 'dart:collection';

import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';

/// One instance per room. Decide before allocating spans, replay entries,
/// delay timers, or text layouts. Never queue stale overlay messages.
class DanmakuFlowLimiter {
  final _clock = Stopwatch()..start();
  final _accepted = ListQueue<int>();
  int? _lastArrival;
  int _fraction = 0;

  bool allow({
    required int density,
    required int maxPerSecond,
    int? elapsedMs,
  }) {
    if (density >= 100 && maxPerSecond <= 0) {
      if (_lastArrival != null) reset();
      return true;
    }
    final now = elapsedMs ?? _clock.elapsedMilliseconds;
    final previous = _lastArrival;
    _lastArrival = now;
    while (_accepted.isNotEmpty && now - _accepted.first >= 1000) {
      _accepted.removeFirst();
    }
    if (maxPerSecond > 0 && _accepted.length >= maxPerSecond) return false;

    // Keep the first message after a quiet interval. Sample bursts evenly
    // with integer arithmetic instead of random runs of misses.
    if (previous == null || now - previous >= 1000 || density >= 100) {
      _fraction = 0;
    } else {
      _fraction += density;
      if (_fraction < 100) return false;
      _fraction -= 100;
    }
    if (maxPerSecond > 0) _accepted.addLast(now);
    return true;
  }

  void reset() {
    _lastArrival = null;
    _fraction = 0;
    _accepted.clear();
  }
}

/// Publish at most once per frame. Both pending and visible history are
/// bounded, including while a backgrounded app receives no frames.
class FrameChatBuffer<T> extends RxList<T> {
  FrameChatBuffer({required this.capacity, this.onAfterLayout})
      : assert(capacity > 0);

  final int capacity;
  final void Function()? onAfterLayout;
  final _pending = ListQueue<T>();
  int? _frameId;
  int _generation = 0;

  void enqueue(T item) {
    if (_pending.length == capacity) _pending.removeFirst();
    _pending.addLast(item);
    _frameId ??= SchedulerBinding.instance.scheduleFrameCallback(_flush);
  }

  void _flush(Duration timestamp) {
    _frameId = null;
    final generation = _generation;
    final overflow = length + _pending.length - capacity;
    if (overflow > 0) value.removeRange(0, overflow);
    value.addAll(_pending);
    _pending.clear();
    refresh();
    if (onAfterLayout != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (generation == _generation) onAfterLayout!();
      });
    }
  }

  @override
  void clear() {
    cancelPending();
    super.clear();
  }

  void cancelPending() {
    _generation++;
    final id = _frameId;
    if (id != null) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _frameId = null;
    _pending.clear();
  }
}
