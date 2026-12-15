import 'package:flutter/material.dart';

/// Fades content as it scrolls under a fixed live room header.
class LiveRoomScrollFade extends StatefulWidget {
  const LiveRoomScrollFade({super.key, required this.child});

  final Widget child;

  @override
  State<LiveRoomScrollFade> createState() => _LiveRoomScrollFadeState();
}

class _LiveRoomScrollFadeState extends State<LiveRoomScrollFade> {
  static const _height = 20.0;
  static const _gradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.transparent, Colors.black],
  );

  double _extent = 0;

  bool _update(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    final extent = metrics.extentBefore.clamp(0.0, _height);
    if (_extent != extent) setState(() => _extent = extent);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // Metrics also cover restored positions and lists that shrink after filtering.
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _update(n.metrics, n.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _update(n.metrics, n.depth),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          // Slide the gradient above the viewport at the start of the list.
          shaderCallback: (bounds) => _gradient.createShader(
            Rect.fromLTWH(0, _extent - _height, bounds.width, _height),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
