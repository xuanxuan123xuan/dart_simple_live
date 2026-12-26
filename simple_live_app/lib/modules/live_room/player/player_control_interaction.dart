import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Only pair taps that won the gesture arena. A drag or long press must never
/// trigger fullscreen, even if it starts immediately after a tap.
class PlayerTapSurface extends StatefulWidget {
  const PlayerTapSurface({
    super.key,
    required this.controlsVisible,
    required this.onTap,
    required this.onDoubleTap,
  });

  final ValueGetter<bool> controlsVisible;
  final VoidCallback onTap;
  final ValueChanged<bool>? onDoubleTap;

  @override
  State<PlayerTapSurface> createState() => _PlayerTapSurfaceState();
}

class _PlayerTapSurfaceState extends State<PlayerTapSurface> {
  Timer? _timeout;
  TapUpDetails? _first;
  bool _wasVisible = false;

  void _reset() {
    _timeout?.cancel();
    _timeout = null;
    _first = null;
  }

  void _handleTap(TapUpDetails details) {
    final first = _first;
    _reset();
    final doubleTap = widget.onDoubleTap;
    if (doubleTap != null) {
      if (first != null &&
          first.kind == details.kind &&
          (first.globalPosition - details.globalPosition).distance <=
              kDoubleTapSlop) {
        doubleTap(_wasVisible);
        return;
      }
      _wasVisible = widget.controlsVisible();
      _first = details;
      // Only expire the pairing window. Never defer the first tap's feedback.
      _timeout = Timer(kDoubleTapTimeout, _reset);
    }
    widget.onTap();
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _handleTap,
        onTapCancel: _reset,
        child: const SizedBox.expand(),
      );
}

/// Keep the bar at its final layout position throughout the transition.
class PlayerControlTransition extends StatelessWidget {
  const PlayerControlTransition({
    super.key,
    required this.visible,
    required this.hiddenOffset,
    required this.child,
  });

  final bool visible;
  final Offset hiddenOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final target = visible ? 1.0 : 0.0;
    return IgnorePointer(
      ignoring: !visible,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: target, end: target),
        duration: Duration(milliseconds: visible ? 120 : 90),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) => Transform.translate(
          offset: hiddenOffset * (1 - value),
          child: Opacity(opacity: value, child: child),
        ),
        child: ExcludeSemantics(excluding: !visible, child: child),
      ),
    );
  }
}
