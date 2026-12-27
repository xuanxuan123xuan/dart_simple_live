import 'package:flutter/material.dart';
import 'package:simple_live_app/app/glass_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';

class SettingsCard extends StatelessWidget {
  final Widget child;
  const SettingsCard({required this.child, Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.iosGlass;
    final plain = AppGlassController.usesPlainSurface(GlassSurfaceRole.content);
    if (plain || glass != null) {
      return Material(
        color: theme.colorScheme.surfaceContainerLow.withAlpha(
          plain || glass?.reduceTransparency == true ? 255 : 218,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: glass?.rim ?? theme.colorScheme.outlineVariant,
            width: 0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    }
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
