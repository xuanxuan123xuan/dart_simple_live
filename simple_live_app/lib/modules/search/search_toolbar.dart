import 'package:flutter/material.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/widgets/glass/glass_popup_menu.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

class SearchToolbar extends StatelessWidget {
  const SearchToolbar({
    required this.controller,
    required this.mode,
    required this.onModeChanged,
    required this.onSearch,
    this.trailing,
    this.site,
    super.key,
  });

  final TextEditingController controller;
  final int mode;
  final ValueChanged<int> onModeChanged;
  final VoidCallback onSearch;
  final Widget? trailing;
  final Site? site;

  static const _labels = ['房间', '主播'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final field = TextField(
      controller: controller,
      autofocus: true,
      textInputAction: TextInputAction.search,
      textAlign: TextAlign.start,
      textAlignVertical: TextAlignVertical.center,
      onSubmitted: (_) => onSearch(),
      decoration: const InputDecoration(
        hintText: "搜点什么吧",
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(horizontal: 8),
      ),
    );
    return AdaptiveBar(
        native: NativeTopBar(
          search: controller,
          site: site,
          onSearch: onSearch,
          insets: EdgeInsets.zero,
          mode: BarAction(_labels[mode], '', null, children: [
            for (final (index, label) in _labels.indexed)
              BarAction(label, '', () => onModeChanged(index),
                  selected: index == mode),
          ]),
        ),
        fallback: GlassSurface(
          role: GlassSurfaceRole.navigation,
          radius: 22,
          // The toolbar is over an opaque search page. Avoid a per-frame
          // backdrop capture while a route is being mounted or resumed.
          liveBackdrop: false,
          child: SizedBox(
            height: 48,
            child: Row(
              spacing: 4,
              children: [
                IconButton(
                  tooltip: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back),
                ),
                GlassPopupMenu<int>(
                  tooltip: '搜索类型',
                  selectedValue: mode,
                  onSelected: onModeChanged,
                  items: [
                    for (final (index, label) in _labels.indexed)
                      GlassPopupMenuItem(index, label),
                  ],
                  child: SizedBox(
                    height: 48,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_labels[mode], style: theme.textTheme.bodyLarge),
                        Icon(
                          Icons.expand_more_rounded,
                          size: 18,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(child: field),
                IconButton(
                  tooltip: '搜索',
                  onPressed: onSearch,
                  icon: const Icon(Icons.search),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
        ));
  }
}
