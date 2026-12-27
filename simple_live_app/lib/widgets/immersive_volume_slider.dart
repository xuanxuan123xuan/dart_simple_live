import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';

/// Compact glass-style volume control intended to float over video content.
class ImmersiveVolumeSlider extends StatelessWidget {
  const ImmersiveVolumeSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.onMute,
    this.muteTooltip = "静音",
    this.inlineVisible = false,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback onMute;
  final String muteTooltip;
  // SmartDialog owns the attached volume popover outside a Flutter route.
  // Only visible inline tiles can use the route-bound platform view.
  final bool inlineVisible;

  static const double width = 184;
  static const double height = 42;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: IosNativeTabs.reduceTransparency,
      builder: (context, reduce, _) {
        final opaque =
            reduce || (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
        if (!Get.isRegistered<AppSettingsController>()) {
          return _panel(context, opaque);
        }
        return Obx(() {
          final mode = AppSettingsController.instance.glassMode.value;
          return _panel(context, opaque, glassOff: mode == AppGlassMode.off);
        });
      },
    );
  }

  Widget _panel(BuildContext context, bool reduce, {bool glassOff = false}) {
    const radius = BorderRadius.all(Radius.circular(height / 2));
    final slider = Slider(
      value: value.clamp(0, 100).toDouble(),
      min: 0,
      max: 100,
      onChanged: onChanged,
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Color(0x52000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          enabled: !reduce,
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: reduce ? const Color(0xFF1A1A1A) : const Color(0xB31A1A1A),
              borderRadius: radius,
              border: glassOff
                  ? Border.all(color: Colors.white.withAlpha(28), width: 0.75)
                  : null,
            ),
            child: SizedBox(
              width: width,
              height: height,
              child: Material(
                color: Colors.transparent,
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 40,
                      child: IconButton(
                        tooltip: muteTooltip,
                        onPressed: onMute,
                        padding: EdgeInsets.zero,
                        splashRadius: 18,
                        icon: const Icon(
                          Remix.volume_mute_line,
                          color: Colors.white70,
                          size: 18,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.5,
                            activeTrackColor: Colors.white.withAlpha(230),
                            inactiveTrackColor: Colors.white.withAlpha(52),
                            thumbColor: Colors.white,
                            overlayColor: Colors.white.withAlpha(24),
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5,
                              elevation: 0,
                              pressedElevation: 0,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                          ),
                          child: inlineVisible
                              ? IosGlassSlider(
                                  dark: true,
                                  height: height,
                                  semanticLabel: '音量',
                                  value: slider.value,
                                  max: 100,
                                  onChanged: onChanged,
                                  fallback: slider,
                                )
                              : slider,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
