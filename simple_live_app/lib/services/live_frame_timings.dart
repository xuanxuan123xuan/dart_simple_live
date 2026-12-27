import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';

/// Flutter reports batches for the whole view. These timings describe UI
/// work during playback, independently of the stream's FPS and mpv counters.
class LiveFrameTimings {
  LiveFrameTimings(this.report);

  final void Function(String summary) report;
  bool _active = false;
  int? _firstVsync;
  int _lastVsync = 0;
  int _frames = 0;
  final _wait = _Stage();
  final _build = _Stage();
  final _raster = _Stage();

  void start() {
    if (_active) return;
    _active = true;
    SchedulerBinding.instance.addTimingsCallback(_record);
  }

  void stop() {
    if (!_active) return;
    _active = false;
    SchedulerBinding.instance.removeTimingsCallback(_record);
    _flush();
  }

  void _record(List<FrameTiming> timings) {
    for (final frame in timings) {
      _lastVsync = frame.timestampInMicroseconds(FramePhase.vsyncStart);
      _firstVsync ??= _lastVsync;
      _frames++;
      _wait.add(frame.vsyncOverhead);
      _build.add(frame.buildDuration);
      _raster.add(frame.rasterDuration);
    }
    if (_frames > 0 && _lastVsync - _firstVsync! >= 5000000) _flush();
  }

  void _flush() {
    if (_frames == 0) return;
    final span = (_lastVsync - _firstVsync!) ~/ 1000;
    report('frames=$_frames spanMs=$span '
        '${_wait.summary("wait")} ${_build.summary("build")} '
        '${_raster.summary("raster")}');
    _frames = 0;
    _firstVsync = null;
  }
}

class _Stage {
  int _peak = 0;
  int _over8 = 0;
  int _over16 = 0;

  void add(Duration duration) {
    final us = duration.inMicroseconds;
    _peak = math.max(_peak, us);
    // Fixed reference thresholds, not an assumption about the current Hz.
    if (us > 8333) _over8++;
    if (us > 16666) _over16++;
  }

  String summary(String name) {
    final text = '${name}MaxUs=$_peak ${name}Over8333us=$_over8 '
        '${name}Over16666us=$_over16';
    _peak = _over8 = _over16 = 0;
    return text;
  }
}
