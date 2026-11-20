import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/utils.dart';

/// Process-wide bridge between app settings and liquid_glass_widgets.
class AppGlassController {
  AppGlassController._();

  static bool _initializationFailed = false;

  static bool get initializationFailed => _initializationFailed;

  static Future<void> initialize() {
    // Liquid glass is disabled for now. Keep this lifecycle hook so callers
    // do not need a platform-specific branch while the feature is hidden.
    return Future<void>.value();
  }

  static Widget wrap(Widget child) => child;

  static GlassQuality? qualityOf(
    BuildContext context, {
    required GlassSurfaceRole role,
  }) {
    final selectedMode = AppSettingsController.instance.glassMode.value;
    final capabilities = AppGlassPlatformCapabilities(
      platform: defaultTargetPlatform,
      isWeb: kIsWeb,
      shaderSupported: ImageFilter.isShaderFilterSupported,
    );
    return AppGlassQualityPolicy.resolve(
      mode: selectedMode,
      role: role,
      capabilities: capabilities,
      initializationFailed: _initializationFailed || Utils.isOhos,
      highContrast: MediaQuery.highContrastOf(context),
    );
  }
}
