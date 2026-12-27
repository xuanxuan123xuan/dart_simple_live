import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/widgets/glass/glass_popup_menu.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

class FollowGroupBar extends StatelessWidget {
  const FollowGroupBar({
    super.key,
    required this.group,
    required this.sort,
    required this.onGroupChanged,
    required this.onSortChanged,
  });

  final FollowGroupMode group;
  final FollowSort sort;
  final ValueChanged<FollowGroupMode> onGroupChanged;
  final ValueChanged<FollowSort> onSortChanged;

  static const _groups = [
    (FollowGroupMode.liveStatus, '按状态', Icons.dynamic_feed_outlined),
    (FollowGroupMode.platform, '按平台', Icons.grid_view_rounded),
    (FollowGroupMode.tag, '按标签', Icons.label_outline),
  ];
  static const _orders = [
    (FollowSort.defaultOrder, '默认排序', Icons.sort, 'line.3.horizontal.decrease'),
    (FollowSort.followed, '关注时间', Icons.schedule, 'clock'),
    (FollowSort.name, '名称', Icons.sort_by_alpha, 'textformat'),
    (FollowSort.platform, '平台', Icons.grid_view_rounded, 'square.grid.2x2'),
    (FollowSort.live, '直播状态', Icons.live_tv, 'tv'),
    (FollowSort.watched, '最近观看', Icons.history, 'clock.arrow.circlepath'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ValueListenableBuilder<String?>(
      valueListenable: IosNativeTabs.contentSession,
      builder: (context, session, _) {
        if (session == null) return _flutterGroup(context, colors);
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 334),
          child: Row(
            children: [
              Expanded(
                child: IosSegments(
                  items: [
                    for (final entry in _groups)
                      IosSegment(entry.$1.name, entry.$2)
                  ],
                  height: 44,
                  selectedIndex:
                      _groups.indexWhere((entry) => entry.$1 == group),
                  onSelected: (index) => onGroupChanged(_groups[index].$1),
                  fallback: Row(children: [
                    for (final (mode, label, _) in _groups)
                      Expanded(child: _groupButton(context, mode, label, null)),
                  ]),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox.square(dimension: 44, child: _sortButton(colors)),
            ],
          ),
        );
      },
    );
  }

  Widget _flutterGroup(BuildContext context, ColorScheme colors) {
    final style = Theme.of(context).textTheme.labelLarge;
    return GlassSurface(
      radius: 18,
      padding: const EdgeInsets.all(4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 326),
        child: LayoutBuilder(builder: (context, constraints) {
          final width = (constraints.maxWidth - 44) / _groups.length;
          final fontSize =
              MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14);
          final showIcons = width >= 3 * fontSize + 40;
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (mode, label, icon) in _groups)
                  Expanded(
                      child: _groupButton(
                          context, mode, label, showIcons ? icon : null)),
                SizedBox.square(dimension: 44, child: _sortButton(colors)),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _groupButton(BuildContext context, FollowGroupMode mode, String label,
      IconData? icon) {
    final colors = Theme.of(context).colorScheme;
    final selected = group == mode;
    final foreground = selected ? colors.primary : colors.onSurfaceVariant;
    final radius = BorderRadius.circular(14);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => onGroupChanged(mode),
          borderRadius: radius,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            decoration: BoxDecoration(
              color:
                  selected ? colors.primary.withAlpha(26) : Colors.transparent,
              borderRadius: radius,
              border: Border.all(
                  color: selected ? colors.primary : Colors.transparent),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: foreground),
                  const SizedBox(width: 8),
                ],
                Flexible(
                    child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: foreground,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                )),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sortButton(ColorScheme colors) {
    final active = sort != FollowSort.defaultOrder;
    return AdaptiveBar.content(
      native: NativeTopBar(
        back: false,
        inlineMenu: BarAction(
          '排序',
          'line.3.horizontal.decrease',
          null,
          selected: active,
          children: [
            for (final (order, label, _, symbol) in _orders)
              BarAction(label, symbol, () => onSortChanged(order),
                  selected: sort == order),
          ],
        ),
      ),
      fallback: GlassPopupMenu<FollowSort>(
        tooltip: '排序',
        selectedValue: sort,
        items: [
          for (final (order, label, icon, _) in _orders)
            GlassPopupMenuItem(order, label, icon: icon),
        ],
        onSelected: onSortChanged,
        child: Icon(Icons.sort,
            size: 20, color: active ? colors.primary : colors.onSurfaceVariant),
      ),
    );
  }
}
