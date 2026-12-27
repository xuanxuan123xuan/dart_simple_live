import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    this.role = GlassSurfaceRole.control,
    this.radius = 16,
    this.circular = false,
    this.padding,
    this.onTap,
    this.onLongPress,
    this.clipBehavior = Clip.antiAlias,
    this.liveBackdrop = false,
    this.disablePlatformViewBackdrop = false,
    this.fallbackColor,
    this.fallbackBorder = false,
    this.showEdgeHighlight = true,
    super.key,
  });

  final Widget child;
  final GlassSurfaceRole role;
  final double radius;

  /// Uses a circular outline instead of superellipse corners. Keep the
  /// surface square so its live backdrop, shadow and hit feedback agree.
  /// [radius] is ignored in this mode.
  final bool circular;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Clip clipBehavior;

  /// Forces the live BackdropFilter path so content moving behind a pinned
  /// surface is sampled in real time. This is intended for floating app bars
  /// and other chrome that sits above a scrolling Flutter scene.
  final bool liveBackdrop;

  /// Keeps the configured glass material but prevents the live BackdropFilter
  /// path from sampling a native video view. This is useful for video-player
  /// chrome that should follow the app glass setting without mirroring video
  /// content or paying for a per-frame backdrop capture.
  final bool disablePlatformViewBackdrop;

  /// Optional opaque colour used when glass is disabled or unavailable. This
  /// lets shared cards preserve transparent or tinted fallback surfaces while
  /// still using the same glass implementation on capable platforms.
  final Color? fallbackColor;

  /// Keeps the outline in the opaque fallback path (glass off). Chat bubbles
  /// opt in so their per-message outline survives when liquid glass is
  /// disabled; every other surface renders flat instead.
  final bool fallbackBorder;

  /// Whether the glass surface draws its directional and Fresnel edge
  /// highlights. Disable this for compact circular controls where the rim can
  /// collapse into short horizontal marks at the top and bottom.
  final bool showEdgeHighlight;

  @override
  Widget build(BuildContext context) {
    // Content keeps its own colours and gestures. Avoid a shader layer and
    // a glass-mode subscription for every card or chat message on iOS.
    if (AppGlassController.usesPlainSurface(role) ||
        !Get.isRegistered<AppSettingsController>()) {
      return _buildSurface(context, quality: null);
    }
    return Obx(() {
      // Establish the GetX dependency before resolving the effective quality.
      final mode = AppSettingsController.instance.glassMode.value;
      final quality = AppGlassController.qualityOf(context, role: role);
      return _buildSurface(
        context,
        quality: quality,
        glassOff: mode == AppGlassMode.off,
        glassTintAlpha: AppGlassAppearancePolicy.resolve(mode).surfaceTintAlpha,
      );
    });
  }

  Widget _buildSurface(
    BuildContext context, {
    required GlassQuality? quality,
    bool glassOff = false,
    int glassTintAlpha = 0,
  }) {
    final colors = Theme.of(context).colorScheme;
    final content = onTap == null && onLongPress == null
        ? child
        : Material(
            color: Colors.transparent,
            child: InkWell(
              customBorder: circular ? const CircleBorder() : null,
              borderRadius: circular ? null : BorderRadius.circular(radius),
              onTap: onTap,
              onLongPress: onLongPress,
              child: child,
            ),
          );

    if (quality == null) {
      // Video chrome (controls floating over the player) hardcodes a white
      // foreground, so the opaque fallback must stay dark to keep icons and
      // text readable in light theme when glass is disabled.
      final isVideoChrome = role == GlassSurfaceRole.platformViewControl;
      final fallbackColor =
          this.fallbackColor ??
          (isVideoChrome ? Colors.black.withAlpha(102) : colors.surface);
      // Accessibility and initialization fallbacks aren't a request to turn
      // glass off. Keep their dark fill without the off-mode player outline.
      final showBorder = (isVideoChrome && glassOff) || fallbackBorder;
      final borderColor =
          isVideoChrome ? Colors.white.withAlpha(46) : colors.outlineVariant;
      final side =
          showBorder ? BorderSide(color: borderColor) : BorderSide.none;
      final opaque = Theme.of(context)
                  .extension<IosGlassStyle>()
                  ?.reduceTransparency ==
              true ||
          (!kIsWeb &&
              defaultTargetPlatform == TargetPlatform.iOS &&
              MediaQuery.highContrastOf(context));
      return Material(
        color: opaque
            ? Color.alphaBlend(fallbackColor,
                isVideoChrome ? Colors.black : colors.surface.withAlpha(255))
            : fallbackColor,
        clipBehavior: clipBehavior,
        shape: circular
            ? CircleBorder(side: side)
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
                side: side,
              ),
        child: Padding(
          padding: padding ?? EdgeInsets.zero,
          child: content,
        ),
      );
    }

    final glassSettings = showEdgeHighlight
        ? LiquidGlassSettings(
            glassColor: colors.surface.withAlpha(glassTintAlpha),
          )
        : LiquidGlassSettings(
            glassColor: colors.surface.withAlpha(glassTintAlpha),
            lightIntensity: 0,
            glowIntensity: 0,
            fresnelStrength: 0,
            ambientRim: 0,
          );

    return GlassContainer(
      useOwnLayer: true,
      quality: quality,
      settings: glassSettings,
      shape: circular
          ? const LiquidOval()
          : LiquidRoundedSuperellipse(borderRadius: radius),
      padding: padding,
      clipBehavior: clipBehavior,
      platformViewBackdrop: liveBackdrop ||
          (role == GlassSurfaceRole.platformViewControl &&
              !disablePlatformViewBackdrop),
      child: content,
    );
  }
}

/// A glass shell for text-heavy dialogs, sheets, drawers, and popup content.
///
/// Plain [GlassSurface] intentionally exposes more of the backdrop and works
/// well for compact controls. Overlay content gets a softer readability tint
/// so the backdrop remains visible without sacrificing text contrast.
class GlassOverlaySurface extends StatelessWidget {
  const GlassOverlaySurface({
    required this.child,
    this.radius = 20,
    this.padding,
    this.liveBackdrop = false,
    super.key,
  });

  static const readabilityLayerKey =
      ValueKey<String>('glass-overlay-readability-layer');

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final bool liveBackdrop;

  @visibleForTesting
  static Color backgroundColorFor(ThemeData theme) {
    final alpha = theme.brightness == Brightness.dark ? 198 : 184;
    return theme.colorScheme.surfaceContainerHigh.withAlpha(alpha);
  }

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      role: GlassSurfaceRole.content,
      radius: radius,
      padding: padding,
      liveBackdrop: liveBackdrop,
      child: Material(
        key: readabilityLayerKey,
        color: backgroundColorFor(Theme.of(context)),
        child: child,
      ),
    );
  }
}
