import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';

/// 聊天区的主播切换栏。短名字按需占宽，长名字平分剩余空间。
class MultiRoomChatTabs extends StatelessWidget {
  const MultiRoomChatTabs({
    super.key,
    required this.rooms,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<MultiRoomItem> rooms;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _logoSize = 18.0;
  static const _logoGap = 4.0;

  @override
  Widget build(BuildContext context) {
    if (rooms.isEmpty) return const SizedBox.shrink();
    // 按选中时的字重预留宽度，切换主播时标签位置不变。
    final style = DefaultTextStyle.of(context).style.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        );
    final widths = [
      for (final room in rooms)
        TextPainter.computeWidth(
          text: TextSpan(text: room.userName, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        ).ceilToDouble(),
    ];
    return Padding(
      padding: const EdgeInsets.all(6),
      child: LayoutBuilder(builder: (context, constraints) {
        final average = constraints.maxWidth / rooms.length;
        final gap = math.min(4.0, average / 8);
        final padding = math.min(8.0, average / 12);
        final showLogo = average >= 88;
        final extraWidth = padding * 2 + (showLogo ? _logoSize + _logoGap : 0);
        var remaining = constraints.maxWidth - gap * (rooms.length - 1);
        var count = rooms.length;
        var cap = remaining / count;
        for (final width in widths.toList()..sort()) {
          if (count == 1 || width + extraWidth >= cap) break;
          remaining -= width + extraWidth;
          count--;
          cap = remaining / count;
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: gap,
          children: [
            for (var i = 0; i < rooms.length; i++)
              SizedBox(
                width: math.min(widths[i] + extraWidth, cap),
                child: _tab(i, style, padding, showLogo),
              ),
          ],
        );
      }),
    );
  }

  Widget _tab(int index, TextStyle style, double padding, bool showLogo) {
    final room = rooms[index];
    final selected = index == selectedIndex;
    return Semantics(
      button: true,
      selected: selected,
      child: Tooltip(
        message: room.userName,
        excludeFromSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelected(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              foregroundDecoration: BoxDecoration(
                border: Border.all(
                  color: selected ? Colors.white30 : Colors.transparent,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              constraints: const BoxConstraints(minHeight: 36),
              padding: EdgeInsets.symmetric(horizontal: padding),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (showLogo) ...[
                    Image.asset(
                      room.site.logo,
                      width: _logoSize,
                      height: _logoSize,
                      opacity: AlwaysStoppedAnimation(selected ? 1 : 0.5),
                    ),
                    const SizedBox(width: _logoGap),
                  ],
                  Flexible(
                    child: Text(
                      room.userName,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(
                        color: selected ? Colors.white : Colors.white54,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
