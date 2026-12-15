import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:simple_live_core/simple_live_core.dart';

const huyaRankLabels = {
  HuyaRankType.interaction: '互动',
  HuyaRankType.fans: '粉丝',
  HuyaRankType.superFans: '超粉',
  HuyaRankType.guardian: '守护',
  HuyaRankType.vip: '贵宾',
};

class HuyaRankSwitcher extends StatefulWidget {
  const HuyaRankSwitcher({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.child,
  });

  final HuyaRankType selected;
  final ValueChanged<HuyaRankType> onSelected;
  final Widget child;

  @override
  State<HuyaRankSwitcher> createState() => _HuyaRankSwitcherState();
}

class _HuyaRankSwitcherState extends State<HuyaRankSwitcher>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: HuyaRankType.values.length,
      initialIndex: widget.selected.index,
      vsync: this,
      animationDuration: const Duration(milliseconds: 220),
    )..addListener(_onTabChanged);
  }

  @override
  void didUpdateWidget(HuyaRankSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 快捷弹窗和侧栏共用选中项。
    if (oldWidget.selected != widget.selected &&
        _tabs.index != widget.selected.index) {
      _tabs.index = widget.selected.index;
    }
  }

  void _onTabChanged() {
    final type = HuyaRankType.values[_tabs.index];
    if (type != widget.selected) widget.onSelected(type);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Material(
          color: Colors.transparent,
          child: TabBar(
            controller: _tabs,
            labelPadding: EdgeInsets.zero,
            labelColor: colors.onSurface,
            unselectedLabelColor: colors.onSurfaceVariant,
            labelStyle:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            unselectedLabelStyle:
                const TextStyle(fontSize: 14, fontWeight: FontWeight.w400),
            dividerColor: colors.outlineVariant.withAlpha(95),
            indicatorSize: TabBarIndicatorSize.label,
            indicator: UnderlineTabIndicator(
              borderSide: BorderSide(width: 3, color: colors.primary),
              borderRadius: BorderRadius.circular(2),
              insets: const EdgeInsets.symmetric(horizontal: 4),
            ),
            tabs: [
              for (final type in HuyaRankType.values)
                Tab(height: 42, text: huyaRankLabels[type]),
            ],
          ),
        ),
        Expanded(
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                ...ScrollConfiguration.of(context).dragDevices,
                PointerDeviceKind.mouse,
              },
            ),
            child: TabBarView(
              controller: _tabs,
              children: [
                for (final type in HuyaRankType.values)
                  KeyedSubtree(
                    key: ValueKey(type),
                    child: type == widget.selected
                        ? widget.child
                        : const Center(
                            child: CircularProgressIndicator.adaptive()),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
