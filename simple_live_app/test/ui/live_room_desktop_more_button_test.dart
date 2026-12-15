import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

class _TestSettings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _TestRoomController extends LiveRoomController {
  _TestRoomController({required bool collapsed})
      : super(
          pSite: Sites.allSites[Constant.kBiliBili]!,
          pRoomId: '1',
          initialDesktopSidePanelCollapsed: collapsed,
        );

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}

class _TestRoomPage extends LiveRoomPage {
  const _TestRoomPage(this.onMore);

  final VoidCallback onMore;

  @override
  Widget buildMediaPlayer() => const ColoredBox(color: Colors.black);

  @override
  Widget buildUserProfile(
    BuildContext context, {
    bool useStaticSurface = false,
    bool showDividers = true,
  }) =>
      const SizedBox.shrink();

  @override
  Widget buildMessageArea() => const Expanded(child: SizedBox.shrink());

  @override
  void showMore() => onMore();
}

void main() {
  final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  setUp(() {
    Get.testMode = true;
    final settings = Get.put<AppSettingsController>(_TestSettings());
    settings.glassMode.value = AppGlassMode.off;
  });
  tearDown(Get.reset);

  for (final collapsed in [false, true]) {
    testWidgets(
      'desktop more button stays visible with sidebar collapsed=$collapsed',
      (tester) async {
        final controller = Get.put<LiveRoomController>(
          _TestRoomController(collapsed: collapsed),
        );
        var menuOpens = 0;
        await tester.pumpWidget(MaterialApp(
          home: _TestRoomPage(() => menuOpens++),
        ));

        final more = find.byTooltip('更多');
        expect(more, findsOneWidget);
        if (!collapsed) {
          final sidebar = find.ancestor(
            of: more,
            matching: find.byType(GlassSurface),
          );
          final sidebarRect = tester.getRect(sidebar);
          final moreRect = tester.getRect(more);
          expect(sidebarRect.right - moreRect.right, greaterThanOrEqualTo(6));
          expect(moreRect.top - sidebarRect.top, greaterThanOrEqualTo(6));
        }

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(80, 80));
        await tester.pump();
        expect(controller.showControlsState.value, isTrue);
        expect(more, findsOneWidget);

        await mouse.moveTo(const Offset(-10, -10));
        await mouse.removePointer();
        await tester.pump(const Duration(seconds: 6));
        expect(controller.showControlsState.value, isFalse);
        expect(find.byTooltip('返回'), findsNothing);
        expect(more, findsOneWidget);

        await tester.tap(more);
        expect(menuOpens, 1);
      },
      skip: !isDesktop,
    );
  }
}
