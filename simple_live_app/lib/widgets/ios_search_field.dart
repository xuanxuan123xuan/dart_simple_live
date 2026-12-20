import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The toolbar keys this view by controller and brightness. Changing search
/// mode keeps UIKit's selection, marked text and keyboard intact.
class IosSearchField extends StatefulWidget {
  const IosSearchField({
    required super.key,
    required this.controller,
    required this.dark,
    required this.onSearch,
    required this.fallback,
  });

  final TextEditingController controller;
  final bool dark;
  final VoidCallback onSearch;
  final TextField fallback;

  @override
  State<IosSearchField> createState() => _IosSearchFieldState();
}

class _IosSearchFieldState extends State<IosSearchField> {
  static const _type = 'simple_live/ios_search_field';
  MethodChannel? _channel;
  late String _nativeText;
  late final Timer _timeout;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _nativeText = widget.controller.text;
    widget.controller.addListener(_sync);
    _timeout = Timer(const Duration(seconds: 2), _fallback);
  }

  void _created(int id) {
    if (!mounted || _failed) return;
    _timeout.cancel();
    final channel = _channel = MethodChannel('$_type/$id');
    channel.setMethodCallHandler((call) async {
      final text = call.arguments;
      if (!mounted || _failed || text is! String) return;
      if (call.method != 'changed' && call.method != 'submit') return;
      // Never echo UIKit edits back into the IME during Chinese composition.
      _nativeText = text;
      if (widget.controller.text != text) widget.controller.text = text;
      if (call.method == 'submit') widget.onSearch();
    });
    _sync();
    if (ModalRoute.isCurrentOf(context) == false) _blur();
  }

  void _sync() {
    final text = widget.controller.text;
    if (_channel == null || text == _nativeText) return;
    _nativeText = text;
    unawaited(_send('setText', text));
  }

  Future<void> _send(String method, [String? text]) async {
    final channel = _channel;
    if (channel == null) return;
    try {
      final ok = await channel
          .invokeMethod<bool>(method, text)
          .timeout(const Duration(seconds: 2));
      if (ok != true) _fallback();
    } on Exception {
      _fallback();
    }
  }

  void _blur() => unawaited(_send('blur'));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _blur();
  }

  void _fallback() {
    if (!mounted || _failed) return;
    _channel?.setMethodCallHandler(null);
    _channel = null;
    setState(() => _failed = true);
  }

  @override
  void dispose() {
    _timeout.cancel();
    widget.controller.removeListener(_sync);
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback;
    return TapRegion(
      onTapOutside: (_) => _blur(),
      child: SizedBox(
        height: 40,
        child: UiKitView(
          viewType: _type,
          creationParamsCodec: const StandardMessageCodec(),
          creationParams: {
            'text': _nativeText,
            'dark': widget.dark,
            'placeholder': widget.fallback.decoration?.hintText,
          },
          onPlatformViewCreated: _created,
        ),
      ),
    );
  }
}
