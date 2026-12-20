import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';

class IosToast extends StatelessWidget {
  const IosToast(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<EdgeInsets?>(
      valueListenable: IosNativeTabs.visibleInsets,
      builder: (context, insets, child) {
        // A floating bar can leave the content guide at the safe-area edge.
        final bottom =
            insets == null || (insets.horizontal > 0 && insets.bottom == 0)
                ? 50.0
                : math.max(96.0, insets.bottom + 12);
        return Padding(
          padding: EdgeInsets.fromLTRB(30, 50, 30, bottom),
          child: child,
        );
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF606060) : Colors.black,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
          child: Text(message, style: const TextStyle(color: Colors.white)),
        ),
      ),
    );
  }
}
