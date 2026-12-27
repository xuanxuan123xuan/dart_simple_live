import 'package:flutter/material.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';

class GlassPopupMenuItem<T> {
  const GlassPopupMenuItem(this.value, this.label,
      {this.icon, this.enabled = true});

  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;
}

/// Keeps Flutter's popup route, focus handling and screen-edge constraints.
class GlassPopupMenu<T> extends StatelessWidget {
  const GlassPopupMenu({
    required this.tooltip,
    required this.items,
    required this.onSelected,
    this.selectedValue,
    this.nativeSymbol,
    this.icon,
    this.child,
    super.key,
  }) : assert(icon == null || child == null);

  final String tooltip;
  final String? nativeSymbol;
  final List<GlassPopupMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final T? selectedValue;
  final Widget? icon;
  final Widget? child;

  static const _radius = 16.0;
  static const _padding = EdgeInsets.all(8);

  @override
  Widget build(BuildContext context) {
    // PopupMenuButton subtracts half the vertical padding for icon triggers.
    final gap = 4.0 + (child == null ? _padding.vertical / 2 : 0);
    final menu = PopupMenuButton<T>(
      tooltip: tooltip,
      padding: _padding,
      position: PopupMenuPosition.under,
      offset: Offset(0, gap),
      borderRadius: BorderRadius.circular(_radius),
      color: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(_radius)),
      ),
      clipBehavior: Clip.antiAlias,
      menuPadding: EdgeInsets.zero,
      onSelected: onSelected,
      itemBuilder: (_) => [
        _GlassMenuPanel<T>(items: items, selectedValue: selectedValue),
      ],
      icon: icon,
      child: child,
    );
    final symbol = nativeSymbol;
    if (symbol == null || items.isEmpty) return menu;
    return IosGlassButton(
      fallback: menu,
      action: IosAction(tooltip, symbol, null,
          selected: selectedValue != null && selectedValue != items.first.value,
          children: [
            for (final item in items)
              IosAction(item.label, '',
                  item.enabled ? () => onSelected(item.value) : null,
                  selected: selectedValue == item.value),
          ]),
    );
  }
}

// A single route entry gives the entire menu one clipped backdrop. Each
// PopupMenuItem still handles its own semantics, keyboard input and pop.
class _GlassMenuPanel<T> extends PopupMenuEntry<T> {
  const _GlassMenuPanel({required this.items, required this.selectedValue});

  final List<GlassPopupMenuItem<T>> items;
  final T? selectedValue;

  @override
  double get height => items.length * kMinInteractiveDimension + 12;

  @override
  bool represents(T? value) => items.any((item) => item.value == value);

  @override
  State<_GlassMenuPanel<T>> createState() => _GlassMenuPanelState<T>();
}

class _GlassMenuPanelState<T> extends State<_GlassMenuPanel<T>> {
  @override
  Widget build(BuildContext context) {
    return GlassOverlaySurface(
      radius: GlassPopupMenu._radius,
      liveBackdrop: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in widget.items)
              PopupMenuItem<T>(
                value: item.value,
                enabled: item.enabled,
                child: Semantics(
                  selected: widget.selectedValue == null
                      ? null
                      : item.value == widget.selectedValue,
                  child: Row(
                    children: [
                      if (item.icon != null) ...[
                        Icon(item.icon, size: 22),
                        const SizedBox(width: 12),
                      ],
                      Expanded(child: Text(item.label)),
                      if (item.value == widget.selectedValue) ...[
                        const SizedBox(width: 12),
                        Icon(Icons.check_rounded,
                            size: 20,
                            color: Theme.of(context).colorScheme.primary),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
