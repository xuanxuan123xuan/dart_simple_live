import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/indexed_navigation_layout.dart';
import 'package:simple_live_app/widgets/ios_site_tabs.dart';

/// Site selector with the same focused glass indicator used by the bottom
/// navigation bar. It stays synchronized with horizontal [TabBarView] swipes.
class SiteGlassTabBar extends StatelessWidget {
  const SiteGlassTabBar({
    required this.controller,
    this.iconOnly,
    this.sites,
    super.key,
  });

  final TabController controller;
  final bool? iconOnly;
  final List<Site>? sites;

  List<Site> get _sites => sites ?? Sites.supportSites;

  bool _iconOnlyFor(BuildContext context) =>
      iconOnly ??
      (PlatformUtils.isMobileApp &&
          MediaQuery.sizeOf(context).shortestSide < 600);

  @override
  Widget build(BuildContext context) {
    final compact = _iconOnlyFor(context);
    if (IndexedNavigationLayout.usesNativeTabs(context)) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return LayoutBuilder(builder: (context, constraints) {
        final metrics = _metricsFor(constraints, iconOnly: compact);
        final icons = compact || metrics.tabWidth < 80;
        return Center(
          child: SizedBox(
            width: metrics.barWidth,
            height: icons ? 44 : 48,
            child: IosSiteTabs(
              key: ValueKey((controller, icons, dark)),
              controller: controller,
              sites: _sites,
              iconOnly: icons,
              dark: dark,
              fallback: _flutterBar(compact),
            ),
          ),
        );
      });
    }
    return _flutterBar(compact);
  }

  Widget _flutterBar(bool compact) {
    final animation = controller.animation;
    return AnimatedBuilder(
      // Listen to both sources: the animation exposes fractional positions
      // during a TabBarView swipe, while the controller exposes
      // indexIsChanging transitions for platform-selector taps.
      animation: animation == null
          ? controller
          : Listenable.merge([animation, controller]),
      builder: (context, _) {
        // Continuous indicator position (0..tabCount-1) so the selector tracks
        // the body TabBarView swipe instead of only jumping on index change.
        final tabCount = controller.length <= 0 ? 1 : controller.length;
        final rawPosition =
            controller.animation?.value ?? controller.index.toDouble();
        final position = rawPosition.clamp(0.0, (tabCount - 1).toDouble());
        if (!Get.isRegistered<AppSettingsController>()) {
          return _buildFallback(context, iconOnly: compact, position: position);
        }
        return Obx(() {
          final mode = AppSettingsController.instance.glassMode.value;
          final quality = AppGlassController.qualityOf(
            context,
            role: GlassSurfaceRole.navigation,
          );
          if (quality == null) {
            return _buildFallback(
              context,
              iconOnly: compact,
              position: position,
            );
          }
          return _buildGlass(
            context,
            quality,
            AppGlassAppearancePolicy.resolve(mode),
            compact,
            position,
          );
        });
      },
    );
  }

  Widget _buildGlass(
    BuildContext context,
    GlassQuality quality,
    AppGlassAppearanceProfile appearance,
    bool iconOnly,
    double position,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = _metricsFor(constraints, iconOnly: iconOnly);
        final colors = Theme.of(context).colorScheme;
        return Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: metrics.barWidth,
            child: GlassTabBar.inline(
              key: const ValueKey<String>('site-glass-tab-bar'),
              tabs: [
                for (final site in _sites)
                  GlassTab(
                    icon: Image.asset(site.logo, width: 21, height: 21),
                    label: iconOnly ? null : site.name,
                    semanticLabel: site.name,
                  ),
              ],
              selectedIndex: controller.index,
              // Only a page swipe owns the continuous position. At rest and
              // after animateTo completes, let the selection spring finish
              // naturally instead of snapping it to the page's final frame.
              indicatorPosition: !controller.indexIsChanging &&
                      controller.offset.abs() > precisionErrorTolerance
                  ? position
                  : null,
              onTabSelected: controller.animateTo,
              backgroundKey: LiquidGlassScope.of(context),
              quality: quality,
              barHeight: iconOnly ? 56 : 48,
              barBorderRadius: iconOnly ? 28 : 24,
              tabWidth: metrics.tabWidth,
              iconSize: iconOnly ? 24 : 21,
              labelFontSize: 13,
              iconLabelSpacing: iconOnly ? 0 : 6,
              tabPadding: iconOnly
                  ? const EdgeInsets.symmetric(horizontal: 4, vertical: 4)
                  : const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              indicatorExpansion:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              indicatorBorderRadius: iconOnly ? 26 : 20,
              indicatorPinchStrength: 0.55,
              magnification: 1.04,
              pressScale: 1.025,
              settings: LiquidGlassSettings(
                glassColor:
                    colors.surface.withAlpha(appearance.navigationTintAlpha),
                thickness: 24,
                blur: 10,
                refractiveIndex: 1.24,
                chromaticAberration: 0.012,
                lightIntensity: 0.62,
                saturation: 1.35,
                ambientRim: 0.16,
              ),
              indicatorColor: colors.primaryContainer
                  .withAlpha(appearance.indicatorTintAlpha),
              indicatorSettings: LiquidGlassSettings(
                glassColor: colors.primaryContainer
                    .withAlpha(appearance.indicatorGlassTintAlpha),
                thickness: 34,
                blur: 7,
                refractiveIndex: 1.38,
                chromaticAberration: 0.018,
                lightIntensity: 0.78,
                saturation: 1.48,
                ambientRim: 0.28,
              ),
              selectedLabelColor: colors.onPrimaryContainer,
              unselectedLabelColor: colors.onSurfaceVariant,
              selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600),
              unselectedLabelStyle:
                  const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFallback(
    BuildContext context, {
    required bool iconOnly,
    required double position,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final neutralBorder =
        (theme.brightness == Brightness.dark ? Colors.white : Colors.black)
            .withAlpha(theme.brightness == Brightness.dark ? 42 : 28);
    final activeIndex = position.round().clamp(0, _sites.length - 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = _metricsFor(constraints, iconOnly: iconOnly);
        final tabWidth = metrics.tabWidth;
        final barWidth = metrics.barWidth;
        final indicatorLeft = tabWidth * position + 2;
        final indicatorWidth = math.max(0.0, tabWidth - 4).toDouble();
        return Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: barWidth,
            child: Material(
              key: const ValueKey<String>('site-tab-bar-fallback'),
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(iconOnly ? 28 : 24),
                side: BorderSide(
                  color: neutralBorder,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: iconOnly ? 56 : 48,
                child: Stack(
                  children: [
                    Positioned(
                      key: const ValueKey<String>(
                        'site-tab-bar-fallback-indicator',
                      ),
                      left: indicatorLeft,
                      top: 2,
                      bottom: 2,
                      width: indicatorWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primary.withAlpha(
                            theme.brightness == Brightness.dark ? 52 : 24,
                          ),
                          borderRadius:
                              BorderRadius.circular(iconOnly ? 26 : 20),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < _sites.length; i++)
                            SizedBox(
                              width: tabWidth,
                              height: double.infinity,
                              child: Semantics(
                                button: true,
                                selected: activeIndex == i,
                                label: _sites[i].name,
                                child: InkWell(
                                  onTap: () => controller.animateTo(i),
                                  borderRadius: BorderRadius.circular(
                                    iconOnly ? 26 : 20,
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    margin: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(
                                        iconOnly ? 26 : 20,
                                      ),
                                      border: Border.all(
                                        color: activeIndex == i
                                            ? colors.primary
                                            : Colors.transparent,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Image.asset(
                                          _sites[i].logo,
                                          width: 21,
                                          height: 21,
                                        ),
                                        if (!iconOnly) ...[
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              _sites[i].name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: activeIndex == i
                                                    ? colors.primary
                                                    : colors.onSurfaceVariant,
                                                fontWeight: activeIndex == i
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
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
            ),
          ),
        );
      },
    );
  }

  _SiteTabBarMetrics _metricsFor(
    BoxConstraints constraints, {
    required bool iconOnly,
  }) {
    final maxTabWidth = iconOnly ? 56.0 : 112.0;
    final availableWidth = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : _sites.length * maxTabWidth;
    final tabWidth =
        (availableWidth / _sites.length).clamp(0.0, maxTabWidth).toDouble();
    return _SiteTabBarMetrics(
      tabWidth: tabWidth,
      barWidth: tabWidth * _sites.length,
    );
  }
}

class _SiteTabBarMetrics {
  const _SiteTabBarMetrics({required this.tabWidth, required this.barWidth});

  final double tabWidth;
  final double barWidth;
}
