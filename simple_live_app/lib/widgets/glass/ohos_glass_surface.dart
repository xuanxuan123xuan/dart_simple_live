import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';

/// Rendering parameters for the Flutter shader-backed HarmonyOS surface.
class OhosGlassAppearance {
  const OhosGlassAppearance({
    required this.blurSigma,
    required this.backgroundAlpha,
    required this.borderAlpha,
    required this.shadowAlpha,
    required this.shaderTintAlpha,
    required this.thickness,
    required this.refractiveIndex,
    required this.chromaticAberration,
    required this.lightIntensity,
    required this.saturation,
    required this.ambientStrength,
    required this.glowIntensity,
  });

  final double blurSigma;
  final int backgroundAlpha;
  final int borderAlpha;
  final int shadowAlpha;
  final double shaderTintAlpha;
  final double thickness;
  final double refractiveIndex;
  final double chromaticAberration;
  final double lightIntensity;
  final double saturation;
  final double ambientStrength;
  final double glowIntensity;

  bool get isEnabled => blurSigma > 0;

  static OhosGlassAppearance resolve(AppGlassMode mode, {required bool dark}) {
    // HarmonyOS temporarily maps every selectable tier to the flat fallback.
    // Keep the setting values available for the shared UI and persistence, but
    // do not instantiate the shader-backed surface on this renderer.
    final values = switch (mode) {
      AppGlassMode.off ||
      AppGlassMode.auto ||
      AppGlassMode.minimal ||
      AppGlassMode.standard ||
      AppGlassMode.premium => const (
          blurSigma: 0.0,
          lightBackground: 255,
          darkBackground: 255,
          border: 0,
          shadow: 0,
          tint: 0.0,
          thickness: 0.0,
          refractiveIndex: 1.0,
          chromaticAberration: 0.0,
          lightIntensity: 0.0,
          saturation: 1.0,
          ambientStrength: 0.0,
          glowIntensity: 0.0,
        ),
    };
    return OhosGlassAppearance(
      blurSigma: values.blurSigma,
      backgroundAlpha: dark ? values.darkBackground : values.lightBackground,
      borderAlpha: values.border,
      shadowAlpha: values.shadow,
      shaderTintAlpha: values.tint,
      thickness: values.thickness,
      refractiveIndex: values.refractiveIndex,
      chromaticAberration: values.chromaticAberration,
      lightIntensity: values.lightIntensity,
      saturation: values.saturation,
      ambientStrength: values.ambientStrength,
      glowIntensity: values.glowIntensity,
    );
  }
}

/// Shader-backed liquid glass surface for Flutter on HarmonyOS.
///
/// The shader samples a captured Flutter background when a
/// [LiquidGlassScope] is available. Without a capture scope it still renders
/// the synthetic body, edge lighting, and chromatic rim instead of silently
/// degrading to a flat translucent rectangle.
class OhosGlassSurface extends StatelessWidget {
  const OhosGlassSurface({
    required this.child,
    this.radius = 22,
    this.padding,
    this.clipBehavior = Clip.antiAlias,
    this.mode,
    this.backgroundKey,
    super.key,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Clip clipBehavior;
  final GlobalKey? backgroundKey;

  /// An explicit mode is used by [GlassSurface], which already listens to the
  /// settings controller. Direct users can omit it and this widget will listen
  /// to the controller itself.
  final AppGlassMode? mode;

  @override
  Widget build(BuildContext context) {
    if (mode != null || !Get.isRegistered<AppSettingsController>()) {
      return _buildSurface(context, mode ?? AppGlassMode.defaultMode);
    }
    return Obx(
      () => _buildSurface(
        context,
        AppSettingsController.instance.glassMode.value,
      ),
    );
  }

  Widget _buildSurface(BuildContext context, AppGlassMode mode) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final appearance = OhosGlassAppearance.resolve(mode, dark: dark);
    final backgroundAlpha = highContrast
        ? 226
        : appearance.backgroundAlpha;
    final borderAlpha = highContrast ? 150 : appearance.borderAlpha;
    final shadowAlpha = highContrast ? 34 : appearance.shadowAlpha;

    final borderRadius = BorderRadius.circular(radius);
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withAlpha(backgroundAlpha),
        borderRadius: borderRadius,
        border: Border.all(
          color: colors.outlineVariant.withAlpha(borderAlpha),
          width: 0.8,
        ),
        boxShadow: shadowAlpha == 0
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withAlpha(shadowAlpha),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Padding(
        padding: padding ?? EdgeInsets.zero,
        child: child,
      ),
    );

    if (!appearance.isEnabled || highContrast) {
      return ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: clipBehavior,
        child: fallback,
      );
    }

    final glass = LightweightLiquidGlass(
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      backgroundKey: backgroundKey ?? LiquidGlassScope.of(context),
      skipBackdropBlur: true,
      glowIntensity: appearance.glowIntensity,
      settings: LiquidGlassSettings(
        glassColor: colors.surface.withValues(
          alpha: appearance.shaderTintAlpha,
        ),
        thickness: appearance.thickness,
        blur: appearance.blurSigma,
        refractiveIndex: appearance.refractiveIndex,
        chromaticAberration: appearance.chromaticAberration,
        lightIntensity: appearance.lightIntensity,
        saturation: appearance.saturation,
        ambientStrength: appearance.ambientStrength,
      ),
      child: Padding(
        padding: padding ?? EdgeInsets.zero,
        child: child,
      ),
    );

    return ClipRRect(
      borderRadius: borderRadius,
      clipBehavior: clipBehavior,
      child: Container(
        decoration: BoxDecoration(
          boxShadow: shadowAlpha == 0
              ? const []
              : [
                  BoxShadow(
                    color: Colors.black.withAlpha(shadowAlpha),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: borderRadius,
          border: Border.all(
            color: colors.outlineVariant.withAlpha(borderAlpha),
            width: 0.8,
          ),
        ),
        child: glass,
      ),
    );
  }
}
