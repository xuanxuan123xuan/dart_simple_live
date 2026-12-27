import 'package:flutter/material.dart';
import 'package:simple_live_app/app/glass_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

class SettingsCard extends StatelessWidget {
  final Widget child;
  const SettingsCard({required this.child, Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (AppGlassController.usesPlainSurface(GlassSurfaceRole.content)) {
      // Keep ink feedback on the page or sheet without painting a group frame.
      return Material(type: MaterialType.transparency, child: child);
    }
    final theme = Theme.of(context);
    return GlassSurface(
      role: GlassSurfaceRole.content,
      radius: 14,
      fallbackColor: theme.colorScheme.surface.withAlpha(
        theme.brightness == Brightness.dark ? 176 : 210,
      ),
      fallbackBorder: true,
      child: child,
    );
  }
}
