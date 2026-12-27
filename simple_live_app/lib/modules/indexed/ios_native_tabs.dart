import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Theme;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/services/guide_service.dart';

import 'indexed_controller.dart';

/// Null insets keep the original Flutter bar, including during the handshake.
class IosNativeTabs extends StatefulWidget {
  static Future<bool> isSupported() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return await _IosNativeTabsState._channel
              .invokeMethod<bool>('isSupported') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  // SmartDialog's overlay is outside the indexed page's MediaQuery.
  static final _visibleInsets = ValueNotifier<EdgeInsets?>(null);
  static ValueListenable<EdgeInsets?> get visibleInsets => _visibleInsets;

  // Pushed routes can use UIKit even when the root tab bar is hidden.
  static bool get isReady => _IosNativeTabsState._owner?._ready ?? false;

  static final _session = ValueNotifier<String?>(null);
  static ValueListenable<String?> get session => _session;
  // A navigation handshake only authorizes bars. Embedders that still
  // use the full UIKit bridge must explicitly opt in for their session.
  static final _contentSession = ValueNotifier<String?>(null);
  static ValueListenable<String?> get contentSession => _contentSession;
  static bool get navigationOnly =>
      !kIsWeb && _IosNativeTabsState._owner?.widget.nativeContent == false;

  static final _reduceTransparency = ValueNotifier(false);
  static ValueListenable<bool> get reduceTransparency => _reduceTransparency;
  static final _blocked = ValueNotifier(false);
  static ValueListenable<bool> get blocked => _blocked;

  static bool get unobstructed {
    if (Get.isRegistered<GuideService>() && Get.find<GuideService>().isActive) {
      return false;
    }
    return !SmartDialog.checkExist(dialogTypes: const {
      SmartAllDialogType.custom,
      SmartAllDialogType.attach,
      SmartAllDialogType.loading,
    });
  }

  const IosNativeTabs({
    super.key,
    required this.enabled,
    this.nativeContent = false,
    required this.controller,
    required this.builder,
  });

  final bool enabled;
  final bool nativeContent;
  final IndexedController controller;
  final Widget Function(BuildContext, EdgeInsets?) builder;

  @override
  State<IosNativeTabs> createState() => _IosNativeTabsState();
}

class _IosNativeTabsState extends State<IosNativeTabs>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('simple_live/ios_tabs');
  static _IosNativeTabsState? _owner;
  static int _nextId = 0;
  String? _session;
  ModalRoute<dynamic>? _route;
  List<String> _ids = const [];
  EdgeInsets? _insets;
  bool _ready = false;
  bool _retryOnResume = false;
  int _request = 0;
  int _version = 0;
  ({
    String selected,
    bool visible,
    bool badge,
    int request,
    bool dark,
    bool contrast
  })? _last;
  bool _dark = false;
  bool _contrast = false;
  Worker? _badgeWorker;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _dark = Theme.of(context).brightness == Brightness.dark;
    _contrast = MediaQuery.highContrastOf(context);
  }

  @override
  void initState() {
    super.initState();
    // The renderer belongs to this host, even when navigation is turned
    // off. Changing a bar must not remount a focused Flutter form.
    _owner = this;
    WidgetsBinding.instance.addObserver(this);
    if (widget.enabled) _start();
  }

  @override
  void didUpdateWidget(IosNativeTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled == widget.enabled &&
        oldWidget.nativeContent == widget.nativeContent &&
        oldWidget.controller == widget.controller) {
      return;
    }
    _stop();
    if (widget.enabled) _start();
  }

  void _start() {
    _retryOnResume = false;
    final session = '${DateTime.now().microsecondsSinceEpoch}-${++_nextId}';
    _session = session;
    _request = _version = 0;
    _ids = [
      for (final item in widget.controller.items)
        Constant.allHomePages.entries
            .firstWhere((e) => e.value.index == item.index)
            .key,
    ];
    _channel.setMethodCallHandler(_handle);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!_owns(session)) return;
      final initialLayout = await _send('configure', {
        'session': session,
        'dark': _dark,
        'contrast': _contrast,
        'items': [
          for (final id in _ids)
            {'id': id, 'title': Constant.allHomePages[id]!.title},
        ],
        'selected': _selected,
      });
      if (!_owns(session)) return;
      final initial = _parseInsets(initialLayout);
      if (initial == null) {
        _failed();
        return;
      }
      _insets ??= initial;
      setState(() => _ready = true);
      IosNativeTabs._session.value = session;
      IosNativeTabs._contentSession.value =
          widget.nativeContent ? session : null;
      _badgeWorker =
          ever(AppUpdateService.instance.updateAvailable, (_) => _sync());
      _watchFrame(session);
    });
    // A lifecycle callback may run when no new frame is scheduled.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _owns(String token) => mounted && token == _session && _owner == this;
  String get _selected => _ids[widget.controller.index.value];

  bool get _visible {
    final route = _route;
    if (route == null ||
        !route.isCurrent ||
        route.animation?.isCompleted == false ||
        route.navigator?.userGestureInProgress == true) {
      return false;
    }
    // The root route becomes current as soon as a pushed page starts popping.
    // Keep the native bar visible during that reverse transition so it does
    // not blink off between the detail page and the glass-backed root page.
    // A forward secondary animation still means another page is being pushed
    // over the root, so the bar remains hidden in that case.
    final secondary = route.secondaryAnimation;
    if (secondary != null &&
        !secondary.isDismissed &&
        secondary.status != AnimationStatus.reverse) {
      return false;
    }
    return IosNativeTabs.unobstructed;
  }

  // SmartDialog overlays do not push routes. Observe only frames the app
  // already renders and send a message only when the snapshot changes.
  void _watchFrame(String session) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_owns(session)) return;
      _sync();
      _watchFrame(session);
    });
  }

  Future<void> _sync() async {
    final session = _session;
    if (session == null || !_owns(session) || !_ready) return;
    IosNativeTabs._blocked.value = !IosNativeTabs.unobstructed;
    final state = (
      selected: _selected,
      visible: _visible,
      badge: AppUpdateService.instance.updateAvailable.value,
      dark: _dark,
      contrast: _contrast,
      request: _request,
    );
    // Layout can change without changing the selection or visibility.
    IosNativeTabs._visibleInsets.value = state.visible ? _insets : null;
    if (_last == state) return;
    _last = state;
    final revision = ++_version;
    final ok = await _send('applyState', {
      'session': session,
      'version': revision,
      'request': state.request,
      'visible': state.visible,
      'selected': state.selected,
      'badge': state.badge,
      'dark': state.dark,
      'contrast': state.contrast,
    });
    if (ok != true && revision == _version && _owns(session)) setState(_failed);
  }

  EdgeInsets? _parseInsets(Object? values) {
    if (values is! List ||
        values.length != 3 ||
        !values.every((v) => v is num && v.isFinite && v >= 0)) {
      return null;
    }
    return EdgeInsets.only(
        left: values[0].toDouble(),
        right: values[1].toDouble(),
        bottom: values[2].toDouble());
  }

  Future<void> _handle(MethodCall call) async {
    final args = call.arguments;
    final session = _session;
    if (args is! Map ||
        session == null ||
        !_owns(session) ||
        args['session'] != session) {
      return;
    }
    switch (call.method) {
      case 'accessibilityChanged':
        IosNativeTabs._reduceTransparency.value =
            args['reduceTransparency'] == true;
      case 'layoutChanged':
        final next = _parseInsets(args['insets']);
        if (next == null || next == _insets) return;
        if (_ready) {
          setState(() => _insets = next);
        } else {
          _insets = next;
        }
      case 'selectIntent':
        final request = args['request'];
        if (!_ready || request is! int || request <= _request) return;
        _request = request;
        final index = _ids.indexWhere((id) => id == args['id']);
        if (index >= 0 && _visible && _last?.visible == true) {
          widget.controller.setIndex(index);
        }
        await _sync();
    }
  }

  Future<Object?> _send(String method, Map<String, Object> args) async {
    try {
      return await _channel
          .invokeMethod<Object>(method, args)
          .timeout(const Duration(seconds: 2));
    } on Exception catch (error) {
      debugPrint('iOS tabs $method: $error');
      return false;
    }
  }

  void _failed() {
    _stop();
    _retryOnResume = true;
  }

  void _stop() {
    _retryOnResume = false;
    _badgeWorker?.dispose();
    _badgeWorker = null;
    final session = _session;
    if (session != null && _owner == this) {
      // A settings change can stop the session during widget build.
      scheduleMicrotask(() {
        if (IosNativeTabs._session.value == session) {
          IosNativeTabs._contentSession.value = null;
          IosNativeTabs._session.value = null;
          IosNativeTabs._blocked.value = false;
          IosNativeTabs._reduceTransparency.value = false;
          IosNativeTabs._visibleInsets.value = null;
        }
      });
      _channel.setMethodCallHandler(null);
      unawaited(_send('dispose', {'session': session}));
    }
    _session = null;
    _last = null;
    _ready = false;
    _insets = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // At most one new handshake per foreground transition. Never retry
      // during configure, or re-enable a session disabled in settings.
      if (widget.enabled && _retryOnResume && _session == null) {
        _start();
        return;
      }
      _last = null;
      _sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    if (_owner == this) _owner = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _ready ? _insets : null);
}
