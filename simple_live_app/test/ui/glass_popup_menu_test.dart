import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/widgets/glass/glass_popup_menu.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

class _TestSettings extends AppSettingsController {
  @override
  // Avoid initializing storage in widget tests.
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  for (final theme in [AppStyle.lightTheme, AppStyle.darkTheme]) {
    testWidgets(
        'more menu stays below the toolbar and opaque on HarmonyOS (${theme.brightness})',
        (tester) async {
      final settings = Get.put<AppSettingsController>(_TestSettings());
      // Legacy glass settings must also use the HarmonyOS opaque fallback.
      settings.glassMode.value = AppGlassMode.standard;
      final selections = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          appBar: AppBar(
            actions: [
              const Text('多开同屏'),
              GlassPopupMenu<String>(
                tooltip: '更多',
                icon: const Icon(Icons.more_vert),
                items: const [
                  GlassPopupMenuItem('data', '数据管理', icon: Icons.file_copy),
                  GlassPopupMenuItem('tags', '标签管理', icon: Icons.label),
                ],
                onSelected: selections.add,
              ),
            ],
          ),
        ),
      ));

      final button = find.byType(GlassPopupMenu<String>);
      final panel = find.byType(GlassOverlaySurface);
      final filters =
          find.descendant(of: panel, matching: find.byType(BackdropFilter));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(panel).dy,
          closeTo(tester.getBottomLeft(button).dy + 4, 0.1));
      void expectOpaqueMenu() {
        expect(filters, findsNothing);
        final base = tester.widget<Material>(
          find.descendant(of: panel, matching: find.byType(Material)).first,
        );
        expect(base.color?.a, 1.0);
      }

      expectOpaqueMenu();
      expect(find.text('数据管理'), findsOneWidget);
      await tester.tap(find.text('标签管理'));
      await tester.pumpAndSettle();
      expect(selections, ['tags']);
      expect(panel, findsNothing);

      settings.glassMode.value = AppGlassMode.off;
      await tester.tap(button);
      await tester.pumpAndSettle();
      expectOpaqueMenu();
      await tester.tapAt(const Offset(20, 200));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(selections, ['tags']);
    });
  }
}
