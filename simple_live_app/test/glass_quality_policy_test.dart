import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';

void main() {
  const mobile = AppGlassPlatformCapabilities(
    platform: TargetPlatform.iOS,
    isWeb: false,
    shaderSupported: true,
  );
  const desktop = AppGlassPlatformCapabilities(
    platform: TargetPlatform.windows,
    isWeb: false,
    shaderSupported: true,
  );

  test('all modes use the Material fallback while glass is disabled', () {
    for (final mode in AppGlassMode.values) {
      expect(
        AppGlassQualityPolicy.resolve(
          mode: mode,
          role: GlassSurfaceRole.navigation,
          capabilities: mobile,
        ),
        isNull,
      );
    }
  });

  test('all legacy modes use the off appearance profile', () {
    final off = AppGlassAppearancePolicy.resolve(AppGlassMode.off);
    for (final mode in AppGlassMode.values) {
      expect(AppGlassAppearancePolicy.resolve(mode), off);
    }
  });

  test('legacy quality requests stay disabled on every platform', () {
    expect(
      AppGlassQualityPolicy.resolve(
        mode: AppGlassMode.premium,
        role: GlassSurfaceRole.navigation,
        capabilities: desktop,
      ),
      isNull,
    );
    expect(
      AppGlassQualityPolicy.resolve(
        mode: AppGlassMode.premium,
        role: GlassSurfaceRole.navigation,
        capabilities: const AppGlassPlatformCapabilities(
          platform: TargetPlatform.android,
          isWeb: false,
          shaderSupported: false,
        ),
      ),
      isNull,
    );
  });

  test('legacy quality requests stay disabled for special surfaces', () {
    for (final role in [
      GlassSurfaceRole.content,
      GlassSurfaceRole.platformViewControl,
    ]) {
      expect(
        AppGlassQualityPolicy.resolve(
          mode: AppGlassMode.premium,
          role: role,
          capabilities: mobile,
        ),
        isNull,
      );
    }
    expect(
      AppGlassQualityPolicy.resolve(
        mode: AppGlassMode.premium,
        role: GlassSurfaceRole.navigation,
        capabilities: mobile,
        highContrast: true,
      ),
      isNull,
    );
  });
}
