import 'package:flutter/material.dart';

/// One controller per panel. The room tab and the fullscreen sheet can both
/// be mounted, but only share the selected filter.
class LiveRoomFollowPages extends StatefulWidget {
  const LiveRoomFollowPages({
    super.key,
    required this.selectedIndex,
    required this.onChanged,
    required this.listBuilder,
    this.shrinkWrap = false,
    this.tagMenu,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final IndexedWidgetBuilder listBuilder;
  final bool shrinkWrap;
  final Widget? tagMenu;

  @override
  State<LiveRoomFollowPages> createState() => _LiveRoomFollowPagesState();
}

class _LiveRoomFollowPagesState extends State<LiveRoomFollowPages>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
    length: LiveRoomFollowFilter.labels.length,
    initialIndex: widget.selectedIndex,
    animationDuration: const Duration(milliseconds: 220),
    vsync: this,
  )..addListener(_selectionChanged);

  void _selectionChanged() {
    if (_tabs.index != widget.selectedIndex) widget.onChanged(_tabs.index);
  }

  @override
  void didUpdateWidget(LiveRoomFollowPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex &&
        widget.selectedIndex != _tabs.index) {
      _tabs.animateTo(widget.selectedIndex);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: LiveRoomFollowFilter(
                  selectedIndex: widget.selectedIndex,
                  onChanged: _tabs.animateTo,
                ),
              ),
              if (widget.tagMenu != null) widget.tagMenu!,
            ],
          ),
        ),
        if (widget.shrinkWrap)
          Flexible(child: widget.listBuilder(context, widget.selectedIndex))
        else
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  widget.listBuilder(context, i),
              ],
            ),
          ),
      ],
    );
  }
}

class LiveRoomFollowFilter extends StatelessWidget {
  const LiveRoomFollowFilter({
    super.key,
    required this.selectedIndex,
    required this.onChanged,
  });

  static const labels = ['全部', '直播中', '未开播', '未确认'];

  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final activeIndex = selectedIndex.clamp(0, labels.length - 1).toInt();
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surfaceContainerLow,
        shape: StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedAlign(
                alignment: AlignmentDirectional(
                  2 * activeIndex / (labels.length - 1) - 1,
                  0,
                ),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1 / labels.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: colors.secondaryContainer,
                      shape: StadiumBorder(
                        side: BorderSide(color: colors.primary.withAlpha(110)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: Row(
                children: [
                  for (var index = 0; index < labels.length; index++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: index == activeIndex,
                        inMutuallyExclusiveGroup: true,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => onChanged(index),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Center(
                              child: Text(
                                labels[index],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: index == activeIndex
                                      ? colors.onSecondaryContainer
                                      : colors.onSurfaceVariant,
                                    fontWeight: index == activeIndex
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
