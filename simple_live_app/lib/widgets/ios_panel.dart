import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';

class PanelResult {
  const PanelResult({this.handled = true, this.action, this.values = const {}});
  final bool handled;
  final String? action;
  final Map<String, dynamic> values;
}

/// One presentation per engine. Only an explicit refusal permits another UI
/// to open. A lost acknowledgement could mean UIKit is already on screen.
class IosPanel {
  static const _channel = MethodChannel('simple_live/ios_panel');
  static const _fallback = PanelResult(handled: false);
  static int _serial = 0;
  static IosPanel? _active;
  static final _lists = <String, Set<PopupRoute<dynamic>>>{};

  static void trackList(String tag, PopupRoute<dynamic> route) {
    (_lists[tag] ??= {}).add(route);
    route.popped.whenComplete(() {
      _lists[tag]?.remove(route);
      if (_lists[tag]?.isEmpty == true) _lists.remove(tag);
    });
  }

  static final observer = _PanelObserver();
  static bool get available =>
      IosNativeTabs.isReady && IosNativeTabs.contentSession.value != null;

  IosPanel._(this.session, this.tag, this.onChange, this.validate);
  final String session;
  final String? tag;
  final void Function(String, Object?)? onChange;
  final String? Function(Map<String, dynamic>)? validate;
  final id = ++_serial;
  final _result = Completer<PanelResult>();
  Map<String, Object> get _key => {'id': id, 'session': session};

  static Future<PanelResult> show({
    required String title,
    String message = '',
    String kind = 'sheet',
    List<Map<String, Object>> items = const [],
    List<Map<String, Object>> actions = const [],
    bool dismissible = true,
    double width = 320,
    String? tag,
    String cancel = '取消',
    void Function(String id, Object? value)? onChange,
    String? Function(Map<String, dynamic> values)? validate,
  }) async {
    final previous = _active;
    if (previous != null && previous._closing) {
      await previous._result.future;
    }
    if (!available) return _fallback;
    if (_active != null) return const PanelResult();
    final panel =
        IosPanel._(IosNativeTabs.contentSession.value!, tag, onChange, validate);
    _active = panel;
    _channel.setMethodCallHandler(panel._handle);
    IosNativeTabs.contentSession.addListener(panel._sessionChanged);
    try {
      final accepted = await panel._send('present', {
        'title': title,
        'message': message,
        'kind': kind,
        'items': items,
        'actions': actions,
        'dismissible': dismissible,
        'width': width,
        'cancel': cancel,
        'validate': validate != null,
      });
      if (!accepted && !panel._closing) panel._complete(_fallback);
    } on MissingPluginException {
      panel._complete(_fallback);
    } on Exception {
      await panel._close();
    }
    return panel._result.future;
  }

  Future<bool> _send(String method, Map<String, Object> data) async =>
      await _channel.invokeMethod<bool>(
          method, {..._key, ...data}).timeout(const Duration(seconds: 3)) ==
      true;

  void _sessionChanged() {
    if (IosNativeTabs.contentSession.value != session) unawaited(_close());
  }

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments;
    if (args is! Map ||
        args['session'] != session ||
        args['id'] != id ||
        _closing ||
        _active != this) {
      return false;
    }
    final action = args['action'];
    final raw = args['values'];
    final values =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    switch (call.method) {
      case 'validate':
        return validate?.call(values);
      case 'change':
        if (action is String) onChange?.call(action, args['value']);
      case 'finish':
        _complete(PanelResult(
            action: action is String ? action : null, values: values));
    }
    return true;
  }

  void _complete(PanelResult result) {
    if (_active != this) return;
    _active = null;
    _channel.setMethodCallHandler(null);
    IosNativeTabs.contentSession.removeListener(_sessionChanged);
    _result.complete(result);
  }

  bool _closing = false;
  Future<void> _close() async {
    if (_active != this) return;
    if (_closing) {
      await _result.future;
      return;
    }
    _closing = true;
    try {
      await _send('dismiss', {});
    } on Exception {
      // The old engine may already have been detached.
    } finally {
      _complete(const PanelResult());
    }
  }

  static Future<void> dismiss(String tag) async {
    final routes = _lists.remove(tag);
    if (routes != null) {
      for (final route in routes.toList().reversed) {
        if (route.isActive) route.navigator?.removeRoute(route);
      }
    }
    final panel = _active;
    if (panel != null && panel.tag == tag) await panel._close();
  }

  static Future<void> update(String tag,
      {String? title,
      String? message,
      List<Map<String, Object>>? items}) async {
    final panel = _active;
    if (panel == null || panel.tag != tag || panel._closing) return;
    try {
      await panel._send('update', {
        if (title != null) 'title': title,
        if (message != null) 'message': message,
        if (items != null) 'items': items,
      });
    } on Exception {
      await panel._close();
    }
  }
}

class _PanelObserver extends NavigatorObserver {
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    if (previousTopRoute != null &&
        (topRoute is PageRoute || previousTopRoute is PageRoute)) {
      unawaited(IosPanel._active?._close());
    }
  }
}
