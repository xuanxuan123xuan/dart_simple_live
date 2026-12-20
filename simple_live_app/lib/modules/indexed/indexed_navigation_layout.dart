import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The lists extend behind the bottom bar. A side bar instead reduces the
/// available width, including the width used for responsive grid columns.
class IndexedNavigationLayout extends StatelessWidget {
  const IndexedNavigationLayout(
      {super.key, required this.insets, required this.child});

  final EdgeInsets? insets;
  final Widget child;

  // Wait for the native tabs handshake before embedding UIKit selectors.
  static bool usesNativeTabs(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ListClearance>()?.nativeTabs ??
      false;

  static double listBottom(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ListClearance>()?.bottom ??
      96;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bar = insets ?? EdgeInsets.zero;
    final bottom = math.max(media.padding.bottom, bar.bottom);
    final data = media.removePadding(
        removeLeft: bar.left > 0, removeRight: bar.right > 0);
    return Padding(
      padding: EdgeInsets.only(left: bar.left, right: bar.right),
      child: MediaQuery(
        data: insets == null
            ? media
            : data.copyWith(
                size: Size(math.max(0, media.size.width - bar.horizontal),
                    media.size.height),
                padding: data.padding.copyWith(bottom: bottom),
              ),
        child: _ListClearance(
          nativeTabs: insets != null,
          bottom: insets == null ? 96 : bottom + 8,
          child: child,
        ),
      ),
    );
  }
}

class _ListClearance extends InheritedWidget {
  const _ListClearance({
    required this.nativeTabs,
    required this.bottom,
    required super.child,
  });

  final bool nativeTabs;
  final double bottom;

  @override
  bool updateShouldNotify(_ListClearance oldWidget) =>
      nativeTabs != oldWidget.nativeTabs || bottom != oldWidget.bottom;
}
