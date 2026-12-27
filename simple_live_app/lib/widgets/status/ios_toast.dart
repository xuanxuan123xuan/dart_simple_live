import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';

class IosToast extends StatelessWidget {
  const IosToast(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<EdgeInsets?>(
      valueListenable: IosNativeTabs.visibleInsets,
      builder: (context, insets, child) {
        // A floating bar can leave the content guide at the safe-area edge.
        final bottom =
            insets == null || (insets.horizontal > 0 && insets.bottom == 0)
                ? 50.0
                : math.max(96.0, insets.bottom + 12);
        return Padding(
          padding: EdgeInsets.fromLTRB(30, 50, 30, bottom),
          child:
              IosFeedback(message: message, bottom: bottom, fallback: child!),
        );
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF606060) : Colors.black,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
          child: Text(message, style: const TextStyle(color: Colors.white)),
        ),
      ),
    );
  }
}

/// Bridge the lifetime of the SmartDialog entry, including replacement and
/// early dismissal. UIKit never starts an independent timeout.
class IosFeedback extends StatelessWidget {
  const IosFeedback(
      {super.key,
      required this.message,
      required this.fallback,
      this.bottom = 0,
      this.loading = false});
  final String message;
  final double bottom;
  final bool loading;
  final Widget fallback;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: IosNativeTabs.contentSession,
        builder: (context, session, _) => session == null
            ? fallback
            : _FeedbackEntry(
                key: ValueKey((session, loading)),
                owner: this,
                session: session),
      );
}

class _FeedbackEntry extends StatefulWidget {
  const _FeedbackEntry({super.key, required this.owner, required this.session});
  final IosFeedback owner;
  final String session;
  @override
  State<_FeedbackEntry> createState() => _FeedbackEntryState();
}

class _FeedbackEntryState extends State<_FeedbackEntry> {
  static const _channel = MethodChannel('simple_live/ios_feedback');
  static int _next = 0;
  final _id = ++_next;
  int _version = 0;
  bool _fallback = false;

  Map<String, Object> get _key => {
        'session': widget.session,
        'id': _id,
        'kind': widget.owner.loading ? 'loading' : 'toast',
      };

  @override
  void initState() {
    super.initState();
    unawaited(_show());
  }

  @override
  void didUpdateWidget(_FeedbackEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.owner.message != oldWidget.owner.message ||
        widget.owner.bottom != oldWidget.owner.bottom) {
      unawaited(_show());
    }
  }

  Future<void> _show() async {
    final version = ++_version;
    var accepted = false;
    try {
      accepted = await _channel.invokeMethod<bool>('show', {
            ..._key,
            'message': widget.owner.message,
            'bottom': widget.owner.bottom,
          }).timeout(const Duration(seconds: 1)) ==
          true;
    } on Exception {
      if (mounted && version == _version) unawaited(_hide());
    }
    if (mounted && version == _version && _fallback == accepted) {
      setState(() => _fallback = !accepted);
    }
  }

  Future<void> _hide() async {
    try {
      await _channel.invokeMethod<bool>('hide', _key);
    } on Exception {
      // A failed or detached engine owns no visible feedback.
    }
  }

  @override
  void dispose() {
    unawaited(_hide());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _fallback ? widget.owner.fallback : const SizedBox.shrink();
}
