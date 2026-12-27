import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';

class BarAction {
  const BarAction(this.label, this.symbol, this.invoke,
      {this.selected = false,
      this.children = const [],
      this.icon,
      this.busy = false,
      this.showLabel = false});

  final String label;
  final String symbol;
  final VoidCallback? invoke;
  final bool selected;
  final List<BarAction> children;
  final IconData? icon;
  final bool showLabel;
  final bool busy;

  Widget materialButton() => showLabel
      ? TextButton.icon(
          onPressed: invoke,
          icon: busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(icon),
          label: Text(label))
      : IconButton(tooltip: label, onPressed: invoke, icon: Icon(icon));
}

/// Ordinary pages share the title, actions and progress indicator between
/// renderers. The navigation stack and the callbacks always belong to Flutter.
class PageBar extends StatelessWidget implements PreferredSizeWidget {
  const PageBar(this.title,
      {super.key,
      this.actions = const [],
      this.bottom,
      this.dark = false,
      this.centerTitle});

  final String title;
  final List<BarAction> actions;
  final PreferredSizeWidget? bottom;
  final bool dark;
  final bool? centerTitle;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) => AdaptiveBar(
        fallback: AppBar(
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          centerTitle: centerTitle,
          backgroundColor: dark ? Colors.black : null,
          foregroundColor: dark ? Colors.white : null,
          actions: [for (final action in actions) action.materialButton()],
          bottom: bottom,
        ),
        native: NativeTopBar(
            title: title, actions: actions, dark: dark, bottom: bottom),
      );
}

/// A failure is local to this slot and session. Keep the original AppBar
/// mounted until UIKit acknowledges its first usable layout.
class AdaptiveBar extends StatelessWidget implements PreferredSizeWidget {
  const AdaptiveBar({super.key, required this.fallback, required this.native})
      : _content = false;

  const AdaptiveBar.content(
      {super.key, required this.fallback, required this.native})
      : _content = true;

  final bool _content;

  final Widget fallback;
  final Widget native;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable:
            _content ? IosNativeTabs.contentSession : IosNativeTabs.session,
        builder: (context, session, _) => session == null
            ? fallback
            : _BarScope(
                key: ValueKey(session),
                session: session,
                fallback: fallback,
                child: native),
      );
}

class _BarScope extends InheritedWidget {
  const _BarScope(
      {super.key,
      required this.session,
      required this.fallback,
      required super.child});
  final String session;
  final Widget fallback;

  @override
  bool updateShouldNotify(_BarScope oldWidget) =>
      fallback != oldWidget.fallback;
}

/// An inline control shares the bar's platform view lifecycle and event guards,
/// but owns its content and never reserves status or navigation bar space.
class NativeInlineControl {
  const NativeInlineControl(
    this.data,
    this.onIntent, {
    required this.height,
    this.width,
    this.eager = false,
    this.padding = EdgeInsets.zero,
  });
  final Map<String, Object> data;
  final void Function(String action, Map args, RenderBox view) onIntent;
  final double height;
  final double? width;
  final bool eager;
  final EdgeInsets padding;
}

class NativeTopBar extends StatefulWidget {
  const NativeTopBar(
      {super.key,
      this.title = '',
      this.subtitle = '',
      this.back = true,
      this.backLabel = '返回',
      this.onBack,
      this.actions = const [],
      this.dark = false,
      this.overlay = false,
      this.visible = true,
      this.insets,
      this.bottom,
      this.sites,
      this.tabs,
      this.iconOnly,
      this.search,
      this.site,
      this.onSearch,
      this.mode,
      this.inlineMenu,
      this.control,
      this.sideWidth = 0,
      this.canInteract});

  final String title;
  final String subtitle;
  final bool back;
  final String backLabel;
  final Future<void> Function()? onBack;
  final List<BarAction> actions;
  final bool dark;
  final bool overlay;
  final bool visible;
  final EdgeInsets? insets;
  final PreferredSizeWidget? bottom;
  final List<Site>? sites;
  final TabController? tabs;
  final bool? iconOnly;
  final TextEditingController? search;
  final Site? site;
  final VoidCallback? onSearch;
  final BarAction? mode;

  /// A single menu trigger sized by its parent, without navigation chrome.
  final BarAction? inlineMenu;
  final NativeInlineControl? control;
  final double sideWidth;
  final bool Function()? canInteract;

  @override
  State<NativeTopBar> createState() => _NativeTopBarState();
}

class _NativeTopBarState extends State<NativeTopBar>
    with WidgetsBindingObserver {
  static const _type = 'simple_live/ios_top_bar';
  static const _timeout = Duration(seconds: 2);
  final _id = platformViewsRegistry.getNextPlatformViewId();
  final _focus = FocusNode(debugLabel: 'UIKit navigation bar');
  late final _channel = MethodChannel('$_type/$_id');
  late final String _session;
  ModalRoute<dynamic>? _route;
  late _BarScope _scope;
  UiKitViewController? _view;
  Timer? _creationTimer;
  bool _failed = false;
  bool _started = false;
  bool _busy = false;
  bool _enabled = false;
  bool _active = false;
  bool _ready = false;
  int _version = 0;
  int _lastEvent = 0;
  double _height = kToolbarHeight;
  String? _nativeText;
  Map<String, Object> _state = {};
  final _callbacks = <String, VoidCallback>{};
  Animation<double>? _routeAnimation;
  Animation<double>? _secondaryAnimation;

  Map<String, Object> get _identity => {'session': _session, 'page': _id};
  bool get _owns =>
      mounted &&
      !_failed &&
      IosNativeTabs.isReady &&
      IosNativeTabs.session.value == _session;
  bool get _allowed =>
      _owns &&
      _enabled &&
      widget.visible &&
      (widget.canInteract?.call() ?? true) &&
      _route?.isCurrent == true &&
      _routeTransitionSettled &&
      _route?.navigator?.userGestureInProgress != true &&
      IosNativeTabs.unobstructed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.search?.addListener(_syncText);
  }

  @override
  void didUpdateWidget(NativeTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.search != widget.search) {
      oldWidget.search?.removeListener(_syncText);
      widget.search?.addListener(_syncText);
      _syncText();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = context.dependOnInheritedWidgetOfExactType<_BarScope>()!;
    final route = ModalRoute.of(context);
    if (_route != route) {
      _unbindRouteAnimations();
      _route = route;
      _bindRouteAnimations(route);
    }
    _enabled = TickerMode.valuesOf(context).enabled;
    if (!_started) {
      _started = true;
      _session = _scope.session;
      _create(Directionality.of(context));
    }
  }

  void _bindRouteAnimations(ModalRoute<dynamic>? route) {
    final animation = route?.animation;
    final secondary = route?.secondaryAnimation;
    _routeAnimation = animation;
    _secondaryAnimation = secondary;
    animation?.addStatusListener(_routeAnimationStatusChanged);
    secondary?.addStatusListener(_routeAnimationStatusChanged);
  }

  void _unbindRouteAnimations() {
    _routeAnimation?.removeStatusListener(_routeAnimationStatusChanged);
    _secondaryAnimation?.removeStatusListener(_routeAnimationStatusChanged);
    _routeAnimation = null;
    _secondaryAnimation = null;
  }

  void _routeAnimationStatusChanged(AnimationStatus status) {
    if (mounted) setState(() {});
  }

  bool get _routeTransitionSettled {
    final route = _route;
    // Hero measurement temporarily exposes a completed animation offstage.
    if (route?.offstage == true) return false;
    final animation = route?.animation;
    if (animation != null && !animation.isCompleted) return false;
    final secondary = route?.secondaryAnimation;
    if (secondary != null &&
        !secondary.isDismissed &&
        secondary.status != AnimationStatus.reverse) {
      return false;
    }
    return true;
  }

  Future<void> _create(TextDirection direction) async {
    _creationTimer = Timer(_timeout, _fail);
    _nativeText = widget.search?.text;
    try {
      final view = await PlatformViewsService.initUiKitView(
        id: _id,
        viewType: _type,
        onFocus: () {
          if (_allowed && _active) _focus.requestFocus();
        },
        layoutDirection: direction,
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: {..._identity, 'text': _nativeText},
      );
      if (!_owns) {
        await view.dispose();
        return;
      }
      _creationTimer?.cancel();
      _view = view;
      _channel.setMethodCallHandler(_handle);
      _apply();
      _syncText();
    } on Exception {
      _fail();
    }
  }

  void _fail() {
    if (!mounted || _failed) return;
    _detach();
    setState(() => _failed = true);
  }

  void _detach() {
    _creationTimer?.cancel();
    _channel.setMethodCallHandler(null);
    _view?.dispose();
    _view = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.search?.removeListener(_syncText);
    _unbindRouteAnimations();
    _detach();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _state = {};
      setState(() {});
    }
  }

  Future<void> _apply() async {
    if (_view == null || !_owns || _state.isEmpty) return;
    final version = ++_version;
    try {
      final height = await _channel.invokeMethod<Object>('apply', {
        ..._identity,
        'version': version,
        ..._state,
      }).timeout(_timeout);
      if (!_owns || version != _version) return;
      if (height is! num ||
          !height.isFinite ||
          height < 32 ||
          height > kToolbarHeight) {
        _fail();
      } else if (!_ready || height != _height) {
        setState(() {
          _height = height.toDouble();
          _ready = true;
        });
      }
    } on Exception {
      if (version == _version) _fail();
    }
  }

  void _syncText() {
    final text = widget.search?.text;
    if (text == null || text == _nativeText || _view == null) return;
    _nativeText = text;
    _send('setText', text);
  }

  Future<void> _send(String method, [String? text]) async {
    if (_view == null || !_owns) return;
    try {
      final ok = await _channel.invokeMethod<bool>(
          method, {..._identity, 'text': text}).timeout(_timeout);
      if (ok != true) _fail();
    } on Exception {
      _fail();
    }
  }

  Future<void> _handle(MethodCall call) async {
    final args = call.arguments;
    if (call.method == 'layout') {
      if (_owns &&
          _ready &&
          args is Map &&
          args['session'] == _session &&
          args['page'] == _id &&
          args['version'] == _version) {
        final height = args['height'];
        if (height is num &&
            height.isFinite &&
            height >= 32 &&
            height <= kToolbarHeight &&
            height != _height) {
          setState(() => _height = height.toDouble());
        }
      }
      return;
    }
    // UI edits and gesture endings can cross an unrelated table refresh.
    // These are still scoped to the same view, session, row and event order.
    final streaming = args is Map &&
        widget.control?.data['kind'] == 'list' &&
        args['action'] == 'list' &&
        args['version'] is int &&
        args['version'] > 0 &&
        args['version'] < _version &&
        (const {'holdEnd', 'holdCancel', 'search'}.contains(args['type']) ||
            args['type'] == 'change' &&
                (args['value'] is String || args['value'] is double));
    if (!_allowed ||
        !_active ||
        !_ready ||
        _busy ||
        args is! Map ||
        args['session'] != _session ||
        args['page'] != _id ||
        (args['version'] != _version && !streaming) ||
        args['event'] is! int ||
        args['event'] <= _lastEvent) {
      return;
    }
    _lastEvent = args['event'];
    final action = args['action'];
    if (call.method != 'intent') return;
    if (action == 'edit' || action == 'submit') {
      final text = args['text'];
      final field = widget.search;
      if (text is! String || field == null) return;
      // Never echo an edit back to UIKit while the IME has marked text.
      _nativeText = text;
      if (field.text != text) field.text = text;
      if (action == 'submit') widget.onSearch?.call();
      return;
    }
    if (_route?.animation?.isCompleted == false ||
        _route?.secondaryAnimation?.isDismissed == false) {
      return;
    }
    final control = widget.control;
    if (control != null) {
      final box = context.findRenderObject();
      if (action is String && box is RenderBox && box.hasSize && box.attached) {
        control.onIntent(action, args, box);
      }
      return;
    }
    if (action == 'back' && widget.back) {
      _busy = true;
      try {
        if (widget.onBack != null) {
          await widget.onBack!();
        } else {
          await Navigator.of(context).maybePop();
        }
      } finally {
        _busy = false;
      }
    } else if (action == 'site') {
      final index = args['index'];
      final tabs = widget.tabs;
      if (index is int && tabs != null && index >= 0 && index < tabs.length) {
        tabs.animateTo(index);
      }
    } else {
      _callbacks[action]?.call();
    }
  }

  Map<String, Object> _action(BarAction action, String id) {
    if (action.invoke != null) _callbacks[id] = action.invoke!;
    return {
      'id': id,
      'label': action.label,
      'symbol': action.symbol,
      'enabled': action.invoke != null || action.children.isNotEmpty,
      'selected': action.selected,
      'busy': action.busy,
      'showLabel': action.showLabel,
      'children': [
        for (final (i, child) in action.children.indexed)
          _action(child, '$id.$i')
      ],
    };
  }

  Widget _layout(BuildContext context, BoxConstraints constraints, bool blocked,
      bool gesture) {
    final posture = IphoneDuoPostureService.instance.layout.value;
    final inlineMenu = widget.inlineMenu;
    final control = widget.control;
    final padding = inlineMenu != null || control != null
        ? EdgeInsets.zero
        : widget.insets ?? MediaQuery.paddingOf(context);
    final pane = posture.isHorizontalBookMode ? posture.primaryPane : null;
    final width = control != null
        ? constraints.constrainWidth(control.width ?? constraints.maxWidth)
        : ((pane == null
                    ? constraints.maxWidth
                    : pane.width.clamp(0.0, constraints.maxWidth)) -
                padding.horizontal)
            .clamp(0.0, constraints.maxWidth);
    if (!width.isFinite) return _scope.fallback;
    final dark = widget.dark ||
        widget.overlay ||
        Theme.of(context).brightness == Brightness.dark;
    final settled = _routeTransitionSettled;
    // Detail and player bars slide with their page. Only interaction waits
    // for the route to settle. Keep search, root tabs and inline views deferred.
    final pageBar = widget.back &&
        widget.search == null &&
        control == null &&
        inlineMenu == null;
    final deferSurface = !settled && !pageBar;
    _active = !blocked &&
        !gesture &&
        _enabled &&
        widget.visible &&
        (widget.canInteract?.call() ?? true) &&
        settled &&
        _route?.isCurrent == true;
    _callbacks.clear();
    // UIKit receives the table's actual bounds through the platform view.
    // Toolbar geometry must not invalidate and resend every row on resize.
    final isList = control?.data['kind'] == 'list';
    final sites = widget.sites;
    final next = <String, Object>{
      'title': widget.title,
      'subtitle': widget.subtitle,
      'active': _active,
      'back': widget.back,
      'backLabel': widget.backLabel,
      'dark': dark,
      'overlay': widget.overlay,
      if (!isList) ...{
        'width': width,
        'orientation': MediaQuery.orientationOf(context).name,
        'posture': posture.kind.name,
        'sideWidth': widget.sideWidth,
        'scale': MediaQuery.textScalerOf(context).scale(17),
      },
      'actions': [
        for (final (i, action) in widget.actions.indexed) _action(action, '$i')
      ],
      if (sites != null) ...{
        'siteAccent': Theme.of(context).colorScheme.primary.toARGB32(),
        'contrast': MediaQuery.highContrastOf(context),
        'sites': [
          for (final site in sites) {'title': site.name, 'asset': site.logo}
        ],
        'selected': widget.tabs!.index,
        'iconOnly': (widget.iconOnly ??
                MediaQuery.sizeOf(context).shortestSide < 600) ||
            width - (widget.actions.isEmpty ? 24 : 80) < sites.length * 80,
      },
      if (widget.mode != null) 'mode': _action(widget.mode!, 'mode'),
      if (control != null) 'control': control.data,
      if (inlineMenu != null) 'inlineMenu': _action(inlineMenu, 'menu'),
      if (widget.site != null)
        'site': {'title': widget.site!.name, 'asset': widget.site!.logo},
    };
    // Keep only the message snapshot. A JSON copy would duplicate entire
    // lists and the contents of secure form fields on every keystroke.
    // Deactivate once, then resume with the latest snapshot. Only defer
    // lists in inactive tabs, not a visible form under a modal or gesture.
    final suspended = !_active &&
        _state['active'] == false &&
        (control?.data['kind'] == 'buttons' || (isList && !_enabled));
    if (!deferSurface &&
        !suspended &&
        !const DeepCollectionEquality().equals(_state, next)) {
      _state = next;
      _apply();
    }
    if (!widget.visible) return const SizedBox.shrink();
    if (deferSurface) {
      // Floating tile buttons can be positioned with only one horizontal
      // edge. Keep their explicit size while the route is animating.
      if (control != null) {
        return Padding(
          padding: control.padding,
          child: SizedBox(width: control.width ?? width, height: control.height),
        );
      }
      return SizedBox(
        width: constraints.maxWidth,
        height: _height + (widget.bottom?.preferredSize.height ?? 0),
      );
    }
    if (!_ready) {
      // Building the fallback form would create a platform view for each
      // individual control just before the native table replaces it.
      if (isList) return const SizedBox.expand();
      if (!settled) return IgnorePointer(child: _scope.fallback);
      return _scope.fallback;
    }
    if (control != null) {
      return Padding(
        padding: control.padding,
        child: SizedBox(
          width: control.width ?? double.infinity,
          height: control.height,
          child: ExcludeSemantics(
            excluding: !_active,
            child: IgnorePointer(
              ignoring: !_active,
              child: widget.search == null && control.data['kind'] != 'list'
                  ? _BarSurface(controller: _view!, eager: control.eager)
                  : _focusableSurface(eager: control.eager),
            ),
          ),
        ),
      );
    }
    if (inlineMenu != null) {
      return ExcludeSemantics(
        excluding: !_active,
        child: IgnorePointer(
          ignoring: !_active,
          child: _BarSurface(controller: _view!, eager: false),
        ),
      );
    }
    final view = _focusableSurface();
    return PopScope(
      canPop: !blocked,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: EdgeInsets.only(
              top: padding.top, left: padding.left, right: padding.right),
          child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: SizedBox(
                  width: width,
                  height: _height,
                  child: ExcludeSemantics(
                      excluding: !_active,
                      child: IgnorePointer(ignoring: !_active, child: view)))),
        ),
        if (widget.bottom != null) widget.bottom!,
      ]),
    );
  }

  // Inline search fields need the same keyboard hand-off as navigation search.
  Widget _focusableSurface({bool eager = true}) {
    final view = Focus(
      focusNode: _focus,
      canRequestFocus: _active,
      onFocusChange: (focused) {
        if (focused && _owns) {
          SystemChannels.textInput.invokeMethod<void>(
              'TextInput.setPlatformViewClient', {'platformViewId': _id});
        }
      },
      child: _BarSurface(controller: _view!, eager: eager),
    );
    return widget.search == null
        ? view
        : TapRegion(onTapOutside: (_) => _send('blur'), child: view);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return _scope.fallback;
    return ValueListenableBuilder<bool>(
      valueListenable: IosNativeTabs.blocked,
      builder: (context, blocked, _) => ValueListenableBuilder<bool>(
        valueListenable: Navigator.of(context).userGestureInProgressNotifier,
        builder: (context, gesture, _) => LayoutBuilder(
          builder: (context, constraints) =>
              Obx(() => _layout(context, constraints, blocked, gesture)),
        ),
      ),
    );
  }
}

// Own the controller so a failed platform_views/create can be caught and the
// whole slot restored. Eager ownership keeps taps out of the video gesture arena.
class _BarSurface extends LeafRenderObjectWidget {
  const _BarSurface({required this.controller, this.eager = true});
  final UiKitViewController controller;
  // Inline menus must let the surrounding list win vertical drags.
  final bool eager;

  @override
  RenderUiKitView createRenderObject(BuildContext context) => RenderUiKitView(
        viewController: controller,
        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        gestureRecognizers: {
          if (eager)
            const Factory<OneSequenceGestureRecognizer>(
                EagerGestureRecognizer.new)
        },
      );

  @override
  void updateRenderObject(BuildContext context, RenderUiKitView renderObject) {
    renderObject.viewController = controller;
  }
}
