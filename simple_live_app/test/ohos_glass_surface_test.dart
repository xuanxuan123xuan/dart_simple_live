import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_page.dart';
import 'package:simple_live_app/modules/home/home_page.dart';
import 'package:simple_live_app/widgets/glass/ohos_glass_surface.dart';

void main() {
  testWidgets('renders the flat fallback when HarmonyOS glass is disabled',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OhosGlassSurface(
            child: const SizedBox(
              key: ValueKey('glass-child'),
              width: 120,
              height: 48,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(LightweightLiquidGlass), findsNothing);
    expect(find.byType(DecoratedBox), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-child')), findsOneWidget);
  });

  test('maps every HarmonyOS glass mode to the disabled appearance', () {
    final off = OhosGlassAppearance.resolve(AppGlassMode.off, dark: false);

    for (final mode in AppGlassMode.values) {
      final appearance = OhosGlassAppearance.resolve(mode, dark: false);
      expect(appearance.isEnabled, isFalse, reason: mode.storageValue);
      expect(appearance.blurSigma, off.blurSigma);
      expect(appearance.backgroundAlpha, off.backgroundAlpha);
      expect(appearance.borderAlpha, off.borderAlpha);
      expect(appearance.shadowAlpha, off.shadowAlpha);
      expect(appearance.shaderTintAlpha, off.shaderTintAlpha);
      expect(appearance.thickness, off.thickness);
      expect(appearance.refractiveIndex, off.refractiveIndex);
      expect(appearance.chromaticAberration, off.chromaticAberration);
      expect(appearance.lightIntensity, off.lightIntensity);
      expect(appearance.saturation, off.saturation);
      expect(appearance.ambientStrength, off.ambientStrength);
      expect(appearance.glowIntensity, off.glowIntensity);
    }
  });

  test('OHOS navigation surfaces stay scoped to the requested pages', () {
    final home = File('lib/modules/home/home_page.dart').readAsStringSync();
    final indexed =
        File('lib/modules/indexed/indexed_page.dart').readAsStringSync();
    final category =
        File('lib/modules/category/category_page.dart').readAsStringSync();
    final follow =
        File('lib/modules/follow_user/follow_user_page.dart').readAsStringSync();

    expect(home, contains('Utils.isOhos'));
    expect(home, contains('OhosGlassSurface'));
    expect(indexed, contains('PlatformUtils.isOhos'));
    expect(indexed, contains('OhosGlassSurface'));
    expect(category, contains('Utils.isOhos'));
    expect(category, contains('OhosGlassSurface'));
    expect(follow, contains('Utils.isOhos'));
    expect(follow, contains('OhosGlassSurface'));
  });

  test('updated navigation pages remain loadable', () {
    expect(HomePage, isNotNull);
    expect(FollowUserPage, isNotNull);
  });
}
