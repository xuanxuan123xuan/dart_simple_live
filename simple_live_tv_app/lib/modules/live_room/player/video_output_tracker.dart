/// Samples are taken by the existing three-second playback watchdog.
/// A decoded size can outlive the Surface, and audio can keep time on its own.
class VideoOutputTracker {
  int _missingSamples = 0;
  int _frozenSamples = 0;
  Duration? _position;
  double? _videoPts;

  void reset() {
    _missingSamples = _frozenSamples = 0;
    _position = null;
    _videoPts = null;
  }

  String? observe({
    required Duration position,
    required bool hasDimensions,
    required bool surfaceReady,
    required String currentVo,
    required String voConfigured,
    required String videoPts,
  }) {
    // Missing mpv properties are returned as empty strings on some builds.
    final missing = currentVo == 'null' ||
        voConfigured == 'no' ||
        (hasDimensions && !surfaceReady) ||
        (!hasDimensions && voConfigured != 'yes');
    final pts = double.tryParse(videoPts);
    final frozen = !missing &&
        pts != null &&
        pts.isFinite &&
        pts == _videoPts &&
        _position != null &&
        position > _position!;
    _position = position;
    _videoPts = pts;
    _missingSamples = missing ? _missingSamples + 1 : 0;
    _frozenSamples = frozen ? _frozenSamples + 1 : 0;
    if (_missingSamples >= 3) return '视频输出未就绪';
    if (_frozenSamples >= 3) return '播放进度前进但视频时间戳停滞';
    return null;
  }
}
