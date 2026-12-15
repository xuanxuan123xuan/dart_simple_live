import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_tab_bar.dart';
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

  IconData _rankIcon(String key, bool active) {
    return switch (HuyaRankType.values.byName(key)) {
      HuyaRankType.interaction => active ? Icons.forum : Icons.forum_outlined,
      HuyaRankType.fans => active ? Icons.people : Icons.people_outline,
      HuyaRankType.superFans => active ? Icons.star : Icons.star_border,
      HuyaRankType.guardian => active ? Icons.shield : Icons.shield_outlined,
      HuyaRankType.vip => active ? Icons.diamond : Icons.diamond_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        LiveRoomTabBar(
          controller: _tabs,
          labels: [
            for (final type in HuyaRankType.values) huyaRankLabels[type]!
          ],
          keys: [for (final type in HuyaRankType.values) type.name],
          onTabSelected: _tabs.animateTo,
          iconBuilder: _rankIcon,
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
