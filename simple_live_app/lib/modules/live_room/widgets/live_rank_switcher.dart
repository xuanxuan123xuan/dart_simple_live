import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_tab_bar.dart';
import 'package:simple_live_core/simple_live_core.dart';

typedef RankTab = ({String label, IconData icon, IconData activeIcon});

const huyaRankTabs = {
  HuyaRankType.interaction: (
    label: '互动',
    icon: Icons.forum_outlined,
    activeIcon: Icons.forum
  ),
  HuyaRankType.fans: (
    label: '粉丝',
    icon: Icons.people_outline,
    activeIcon: Icons.people
  ),
  HuyaRankType.superFans: (
    label: '超粉',
    icon: Icons.star_border,
    activeIcon: Icons.star
  ),
  HuyaRankType.guardian: (
    label: '守护',
    icon: Icons.shield_outlined,
    activeIcon: Icons.shield
  ),
  HuyaRankType.vip: (
    label: '贵宾',
    icon: Icons.diamond_outlined,
    activeIcon: Icons.diamond
  ),
};

class LiveRankSwitcher<T extends Enum> extends StatefulWidget {
  const LiveRankSwitcher({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.child,
  });

  final Map<T, RankTab> tabs;
  final T selected;
  final ValueChanged<T> onSelected;
  final Widget child;

  @override
  State<LiveRankSwitcher<T>> createState() => _LiveRankSwitcherState<T>();
}

class _LiveRankSwitcherState<T extends Enum> extends State<LiveRankSwitcher<T>>
    with TickerProviderStateMixin {
  late TabController _tabs;

  int get _selectedIndex => widget.tabs.keys.toList().indexOf(widget.selected);

  @override
  void initState() {
    super.initState();
    _initTabs();
  }

  void _initTabs() {
    _tabs = TabController(
      length: widget.tabs.length,
      initialIndex: _selectedIndex,
      vsync: this,
      animationDuration: const Duration(milliseconds: 220),
    )..addListener(_onTabChanged);
  }

  @override
  void didUpdateWidget(LiveRankSwitcher<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 刷新后平台可能不再返回分值或粉丝牌。
    if (_tabs.length != widget.tabs.length) {
      _tabs.dispose();
      _initTabs();
    } else if (_tabs.index != _selectedIndex) {
      _tabs.index = _selectedIndex;
    }
  }

  void _onTabChanged() {
    final type = widget.tabs.keys.elementAt(_tabs.index);
    if (type != widget.selected) widget.onSelected(type);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        LiveRoomTabBar(
          controller: _tabs,
          labels: [for (final tab in widget.tabs.values) tab.label],
          keys: [for (final type in widget.tabs.keys) type.name],
          onTabSelected: _tabs.animateTo,
          iconBuilder: (key, active) {
            final tab = widget.tabs[widget.tabs.keys.byName(key)]!;
            return active ? tab.activeIcon : tab.icon;
          },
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
                for (final type in widget.tabs.keys)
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
