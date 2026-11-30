import 'package:flutter/material.dart';

class LiveRoomFollowFilter extends StatelessWidget {
  const LiveRoomFollowFilter({
    super.key,
    required this.selectedIndex,
    required this.onChanged,
  });

  static const labels = ['全部', '直播中', '未开播'];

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
