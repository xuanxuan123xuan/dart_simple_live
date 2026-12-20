import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:simple_live_app/app/sites.dart';

/// Each page owns a separate UIKit selector. SiteTabsController replaces the
/// controller and this keyed view together when sites move or disappear.
class IosSiteTabs extends StatefulWidget {
  const IosSiteTabs({
    required super.key,
    required this.controller,
    required this.sites,
    required this.iconOnly,
    required this.dark,
    required this.fallback,
  });

  final TabController controller;
  final List<Site> sites;
  final bool iconOnly;
  final bool dark;
  final Widget fallback;

  @override
  State<IosSiteTabs> createState() => _IosSiteTabsState();
}

class _IosSiteTabsState extends State<IosSiteTabs> {
  static const _type = 'simple_live/ios_site_tabs';
  MethodChannel? _channel;
  int? _selected;
  bool _failed = false;
  late final Timer _timeout;

  @override
  void initState() {
    super.initState();
    _timeout = Timer(const Duration(seconds: 2), _fallback);
    widget.controller.addListener(_sync);
  }

  void _created(int id) {
    _timeout.cancel();
    final channel = _channel = MethodChannel('$_type/$id');
    channel.setMethodCallHandler((call) async {
      final index = call.arguments;
      if (call.method == 'selected' &&
          mounted &&
          !_failed &&
          index is int &&
          index >= 0 &&
          index < widget.sites.length) {
        _selected = index;
        widget.controller.animateTo(index);
      }
    });
    _sync();
  }

  Future<void> _sync() async {
    final channel = _channel;
    final index = widget.controller.index;
    if (channel == null || index == _selected) return;
    _selected = index;
    try {
      final ok = await channel
          .invokeMethod<bool>('select', index)
          .timeout(const Duration(seconds: 2));
      if (ok != true) _fallback();
    } on Exception {
      _fallback();
    }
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
    _channel?.setMethodCallHandler(null);
    widget.controller.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback;
    return UiKitView(
      viewType: _type,
      creationParamsCodec: const StandardMessageCodec(),
      creationParams: {
        'items': [
          for (final site in widget.sites)
            {'title': site.name, 'asset': site.logo},
        ],
        'iconOnly': widget.iconOnly,
        'dark': widget.dark,
        'selected': widget.controller.index,
      },
      onPlatformViewCreated: _created,
    );
  }
}
