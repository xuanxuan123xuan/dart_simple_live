import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

class SearchToolbar extends StatelessWidget {
  const SearchToolbar({
    required this.controller,
    required this.mode,
    required this.onModeChanged,
    required this.onSearch,
    this.trailing,
    super.key,
  });

  final TextEditingController controller;
  final int mode;
  final ValueChanged<int> onModeChanged;
  final VoidCallback onSearch;
  final Widget? trailing;

  static const _labels = ['房间', '主播'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return GlassSurface(
      role: GlassSurfaceRole.navigation,
      radius: 22,
      liveBackdrop: true,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: Get.back,
              icon: const Icon(Icons.arrow_back),
            ),
            PopupMenuButton<int>(
              tooltip: '搜索类型',
              position: PopupMenuPosition.under,
              offset: const Offset(0, 4),
              color: colors.surfaceContainerHigh,
              elevation: 4,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(18)),
              ),
              clipBehavior: Clip.antiAlias,
              onSelected: onModeChanged,
              itemBuilder: (_) => [
                for (final (index, label) in _labels.indexed)
                  PopupMenuItem(
                    value: index,
                    child: Semantics(
                      selected: mode == index,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(label),
                          if (mode == index)
                            Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: colors.primary,
                            ),
                        ],
                      ),
                    ),
                  ),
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
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.search,
                textAlign: TextAlign.center,
                textAlignVertical: TextAlignVertical.center,
                onSubmitted: (_) => onSearch(),
                decoration: const InputDecoration(
                  hintText: "搜点什么吧",
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
            IconButton(
              tooltip: '搜索',
              onPressed: onSearch,
              icon: const Icon(Icons.search),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}
