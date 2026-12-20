import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class IosSearchButton extends StatefulWidget {
  const IosSearchButton({
    required super.key,
    required this.dark,
    required this.onSearch,
    required this.fallback,
  });

  final bool dark;
  final VoidCallback onSearch;
  final Widget fallback;

  @override
  State<IosSearchButton> createState() => _IosSearchButtonState();
}

class _IosSearchButtonState extends State<IosSearchButton> {
  static const _type = 'simple_live/ios_search_button';
  MethodChannel? _channel;
  late final Timer _timeout;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _timeout = Timer(const Duration(seconds: 2), () {
      setState(() => _failed = true);
    });
  }

  void _created(int id) {
    if (!mounted || _failed) return;
    _timeout.cancel();
    final channel = _channel = MethodChannel('$_type/$id');
    channel.setMethodCallHandler((call) async {
      if (call.method == 'search' && mounted) widget.onSearch();
    });
  }

  @override
  void dispose() {
    _timeout.cancel();
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback;
    return Center(
      child: SizedBox.square(
        dimension: 48,
        child: UiKitView(
          viewType: _type,
          creationParamsCodec: const StandardMessageCodec(),
          creationParams: {'dark': widget.dark},
          onPlatformViewCreated: _created,
        ),
      ),
    );
  }
}
