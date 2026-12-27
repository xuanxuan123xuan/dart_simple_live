import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

class IosAction {
  const IosAction(
    this.label,
    this.symbol,
    this.onPressed, {
    this.selected = false,
    this.showLabel = false,
    this.onAnchor,
    this.children = const [],
  });
  final String label;
  final String symbol;
  final VoidCallback? onPressed;
  final bool selected;
  final bool showLabel;
  final ValueChanged<Rect>? onAnchor;
  final List<IosAction> children;

  Map<String, Object> _encode(String id, Map<String, IosAction> callbacks) {
    callbacks[id] = this;
    return {
      'id': id,
      'label': label,
      'symbol': symbol,
      'selected': selected,
      'showLabel': showLabel,
      'enabled': onPressed != null || onAnchor != null || children.isNotEmpty,
      'children': [
        for (final (index, item) in children.indexed)
          item._encode('$id.$index', callbacks)
      ],
    };
  }
}

class IosGlassButton extends StatelessWidget {
  const IosGlassButton(
      {super.key,
      required this.action,
      required this.fallback,
      this.width = 44,
      this.height = 44,
      this.floating = false,
      this.dark = false,
      this.eager = false});
  final IosAction action;
  final Widget fallback;
  final double width;
  final double height;
  final bool floating;
  final bool dark;
  final bool eager;

  @override
  Widget build(BuildContext context) => IosActionBar(
        actions: [action],
        floating: floating,
        fallback: fallback,
        width: width,
        height: height,
        dark: dark,
        eager: eager,
      );
}

/// One platform view per group. A split separates leading and trailing items.
/// Frames returned by UIKit are local to that view, including in a split pane.
class IosActionBar extends StatelessWidget {
  const IosActionBar(
      {super.key,
      required this.actions,
      required this.fallback,
      this.height = 48,
      this.width,
      this.floating = false,
      this.dark = false,
      this.eager = false,
      this.splitAt,
      this.status,
      this.statusLeading = false,
      this.visible = true,
      this.fullscreenOverlay = false,
      this.canInteract,
      this.padding = EdgeInsets.zero});
  final List<IosAction> actions;
  final Widget fallback;
  final double height;
  final double? width;

  /// Only controls that float above content need their own material.
  final bool floating;
  final bool dark;
  final bool eager;
  final int? splitAt;
  final String? status;

  /// Place the status immediately after the leading actions.
  final bool statusLeading;
  final bool visible;

  /// Fullscreen playback controls share the navigation bar's UIKit session.
  final bool fullscreenOverlay;
  final ValueGetter<bool>? canInteract;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty ||
        (!fullscreenOverlay && IosNativeTabs.navigationOnly)) {
      return fallback;
    }
    final callbacks = <String, IosAction>{};
    final bar = fullscreenOverlay ? AdaptiveBar.new : AdaptiveBar.content;
    return bar(
      fallback: fallback,
      native: NativeTopBar(
        back: false,
        dark: dark,
        visible: visible,
        canInteract: canInteract,
        control: NativeInlineControl({
          'kind': 'buttons',
          'floating': floating,
          if (!floating && !dark && !MediaQuery.highContrastOf(context))
            'accent': Theme.of(context).colorScheme.primary.toARGB32(),
          'items': [
            for (final (i, item) in actions.indexed)
              item._encode('$i', callbacks)
          ],
          if (splitAt != null) 'split': splitAt!,
          if (status != null) 'status': status!,
          if (statusLeading) 'statusLeading': true,
        }, (id, args, box) {
          final item = callbacks[id];
          if (item == null || item.children.isNotEmpty) return;
          final anchor = item.onAnchor;
          if (anchor == null) {
            item.onPressed?.call();
            return;
          }
          final frame = args['frame'];
          if (frame is! List ||
              frame.length != 4 ||
              !frame.every((n) => n is num && n.isFinite)) {
            return;
          }
          final r = Rect.fromLTWH(frame[0].toDouble(), frame[1].toDouble(),
                  frame[2].toDouble(), frame[3].toDouble())
              .shift(padding.topLeft);
          if (r.isEmpty || !(Offset.zero & box.size).overlaps(r)) return;
          anchor(MatrixUtils.transformRect(box.getTransformTo(null), r));
        }, height: height, width: width, eager: eager, padding: padding),
      ),
    );
  }
}

class IosSegment {
  const IosSegment(this.id, this.label, {this.symbol, this.asset});
  final String id;
  final String label;
  final String? symbol;
  final String? asset;
}

class IosSegments extends StatelessWidget {
  const IosSegments(
      {super.key,
      required this.items,
      required this.selectedIndex,
      this.enabled = true,
      required this.onSelected,
      required this.fallback,
      this.dark = false,
      this.height = 48,
      this.padding = EdgeInsets.zero,
      this.eager = false});
  final List<IosSegment> items;
  final int selectedIndex;
  final bool enabled;
  final ValueChanged<int> onSelected;
  final Widget fallback;
  final bool dark;
  final double height;
  final bool eager;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    if (IosNativeTabs.navigationOnly ||
        items.isEmpty ||
        selectedIndex < 0 ||
        selectedIndex >= items.length) {
      return fallback;
    }
    return AdaptiveBar.content(
        fallback: fallback,
        native: NativeTopBar(
          back: false,
          dark: dark,
          control: NativeInlineControl({
            'kind': 'segments',
            'enabled': enabled,
            'items': [
              for (final item in items)
                {
                  'id': item.id,
                  'label': item.label,
                  if (item.symbol != null) 'symbol': item.symbol!,
                  if (item.asset != null) 'asset': item.asset!,
                }
            ],
            'selected': selectedIndex,
          }, (action, args, _) {
            final index = args['index'];
            if (enabled &&
                action == 'select' &&
                index is int &&
                index >= 0 &&
                index < items.length &&
                items[index].id == args['id'] &&
                index != selectedIndex) {
              onSelected(index);
            }
          }, height: height, padding: padding, eager: eager),
        ));
  }
}

class IosGlassSwitch extends StatelessWidget {
  const IosGlassSwitch(
      {super.key,
      required this.value,
      required this.onChanged,
      required this.fallback,
      this.semanticLabel});
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget fallback;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => AdaptiveBar.content(
      fallback: fallback,
      native: NativeTopBar(
          back: false,
          control: NativeInlineControl({
            'kind': 'switch',
            'value': value,
            'enabled': onChanged != null,
            if (semanticLabel != null) 'label': semanticLabel!,
          }, (action, args, _) {
            final next = args['value'];
            if (action == 'change' && next is bool && next != value) {
              onChanged?.call(next);
            }
          }, height: 44, width: 64)));
}

class IosGlassSlider extends StatelessWidget {
  const IosGlassSlider(
      {super.key,
      required this.value,
      required this.onChanged,
      required this.fallback,
      this.min = 0,
      this.max = 1,
      this.dark = false,
      this.height = 44,
      this.divisions,
      this.semanticLabel,
      this.semanticValue});
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final Widget fallback;
  final bool dark;
  final double height;
  final String? semanticLabel;
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    if (IosNativeTabs.navigationOnly || max <= min || !value.isFinite) {
      return fallback;
    }
    return AdaptiveBar.content(
        fallback: fallback,
        native: NativeTopBar(
            back: false,
            dark: dark,
            control: NativeInlineControl({
              'kind': 'slider',
              if (divisions != null) 'divisions': divisions!,
              'value': ((value - min) / (max - min)).clamp(0.0, 1.0),
              'enabled': onChanged != null,
              if (semanticLabel != null) 'label': semanticLabel!,
              if (semanticValue != null) 'displayValue': semanticValue!,
            }, (action, args, _) {
              final next = args['value'];
              if (action != 'change' || next is! num || !next.isFinite) return;
              final steps = divisions;
              final fraction = next.clamp(0.0, 1.0).toDouble();
              final normalized = steps == null || steps <= 0
                  ? fraction
                  : (fraction * steps).round() / steps;
              onChanged?.call(min + normalized * (max - min));
            }, height: height, eager: true)));
  }
}

/// An independently embedded search field with the same UIKit/Flutter state.
class IosSearchInput extends StatefulWidget {
  const IosSearchInput(
      {super.key,
      required this.placeholder,
      required this.onChanged,
      this.initialText = ''});
  final String placeholder;
  final String initialText;
  final ValueChanged<String> onChanged;
  @override
  State<IosSearchInput> createState() => _IosSearchInputState();
}

class _IosSearchInputState extends State<IosSearchInput> {
  late final TextEditingController _controller;
  late String _lastText;
  @override
  void initState() {
    super.initState();
    _lastText = widget.initialText;
    _controller = TextEditingController(text: widget.initialText)
      ..addListener(_changed);
  }

  void _changed() {
    final text = _controller.text;
    if (text == _lastText) return;
    _lastText = text;
    widget.onChanged(text);
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdaptiveBar.content(
        fallback: TextField(
            controller: _controller,
            decoration: InputDecoration(
                labelText: widget.placeholder,
                prefixIcon: const Icon(Icons.search))),
        native: NativeTopBar(
          back: false,
          search: _controller,
          control: NativeInlineControl({
            'kind': 'search',
            'text': _controller.text,
            'placeholder': widget.placeholder,
            'enabled': true,
          }, (_, __, ___) {}, height: 48),
        ),
      );
}
