import 'package:simple_live_app/services/mpv_live_latency_chase_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// One instance per native player. A delayed speed restoration must never
/// resolve the room's current controller after a source change.
class OhosLatencyChase {
  OhosLatencyChase({
    required MpvPlaybackSpeedReader readSpeed,
    required MpvPlaybackSpeedWriter writeSpeed,
    void Function(Object)? onWriteError,
  }) : _service = MpvLiveLatencyChaseService(
          readSpeed: readSpeed,
          writeSpeed: writeSpeed,
          onWriteError: onWriteError,
        );

  final MpvLiveLatencyChaseService _service;
  bool _started = false;
  bool _closed = false;

  Future<void> sample({
    required DateTime now,
    required DateTime? heartbeat,
    required DateTime? cacheAt,
    required double? cacheSeconds,
    required bool playing,
    required bool buffering,
  }) async {
    if (_closed) return;
    bool fresh(DateTime? at) =>
        at != null &&
        !at.isAfter(now) &&
        now.difference(at) < const Duration(seconds: 3);
    final usable = playing &&
        !buffering &&
        fresh(heartbeat) &&
        fresh(cacheAt) &&
        cacheSeconds != null &&
        cacheSeconds.isFinite &&
        cacheSeconds >= 0;
    if (!_started) {
      if (!usable) return;
      _started = true;
      await _service.start(
        latencyMode: 'auto',
        protocol: LiveStreamProtocol.flv,
        platformProfile: MpvLiveLatencyPlatformProfile.resourceConstrained,
        startedAt: now,
      );
      if (_closed) return;
    }
    await _service.observe(
      cacheDurationSeconds: usable ? cacheSeconds : null,
      isBuffering: buffering,
      sampledAt: now,
    );
  }

  Future<void> protect(MpvLiveLatencyProtectionReason reason) async {
    if (_started && !_closed) await _service.protect(reason: reason);
  }

  Future<void> close() async {
    _closed = true;
    if (_started) await _service.stop();
  }
}
