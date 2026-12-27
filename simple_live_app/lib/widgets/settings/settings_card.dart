import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';

class SettingsCard extends StatelessWidget {
  final Widget child;
  const SettingsCard({required this.child, Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // Keep the page or sheet visible even when glass is enabled. The full
    // frosted surface adds a minimum tint and a light-mode drop shadow.
    final content = Material(type: MaterialType.transparency, child: child);
    const role = GlassSurfaceRole.content;
    if (AppGlassController.usesPlainSurface(role) ||
        !Get.isRegistered<AppSettingsController>()) {
      return content;
    }
    return Stack(
      fit: StackFit.passthrough,
      children: [
        content,
        Positioned.fill(
          child: Obx(
              () => AppGlassController.qualityOf(context, role: role) == null
                  ? const SizedBox.shrink()
                  : const GlassSpecularHighlight(
                      shape: LiquidRoundedSuperellipse(borderRadius: 14),
                    )),
        ),
      ],
    );
  }
}
