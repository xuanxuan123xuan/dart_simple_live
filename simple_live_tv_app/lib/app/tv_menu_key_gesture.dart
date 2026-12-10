import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class TvMenuKeyGesture {
  TvMenuKeyGesture({
    required this.onShortPress,
    this.onLongPress,
    this.longPressDuration = const Duration(milliseconds: 600),
  });

  final VoidCallback onShortPress;
  final VoidCallback? onLongPress;
  final Duration longPressDuration;

  Timer? _longPressTimer;
  bool _keyDownSeen = false;
  bool _longPressTriggered = false;

  KeyEventResult handle(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.contextMenu) {
      return KeyEventResult.ignored;
    }

    if (event is KeyDownEvent) {
      if (_keyDownSeen) return KeyEventResult.handled;
      _cancelTimer();
      _keyDownSeen = true;
      _longPressTriggered = false;
      _longPressTimer = Timer(longPressDuration, () {
        _longPressTimer = null;
        if (!_keyDownSeen) return;
        _longPressTriggered = true;
        onLongPress?.call();
      });
      return KeyEventResult.handled;
    }

    if (event is KeyRepeatEvent) {
      return KeyEventResult.handled;
    }

    if (event is KeyUpEvent) {
      _cancelTimer();
      final shouldShortPress = _keyDownSeen && !_longPressTriggered;
      _keyDownSeen = false;
      _longPressTriggered = false;
      if (shouldShortPress) onShortPress();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void cancel() {
    _cancelTimer();
    _keyDownSeen = false;
    _longPressTriggered = false;
  }

  void dispose() => cancel();

  void _cancelTimer() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }
}
