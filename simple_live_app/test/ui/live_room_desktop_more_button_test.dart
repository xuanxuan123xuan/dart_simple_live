import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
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

  Rect actionRect(WidgetTester tester, String label) {
    return tester.getRect(find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is GlassSurface && widget.role == GlassSurfaceRole.control,
      ),
    ));
  }

  testWidgets('phone actions keep equal gaps and clear the bottom inset',
      (tester) async {
    final controller = Get.put<LiveRoomController>(
      _TestRoomController(collapsed: false),
    );
    final settings = AppSettingsController.instance;
    settings.glassMode.value = AppGlassMode.standard;
    controller.followed.value = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(viewPadding: EdgeInsets.only(bottom: 16)),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: SizedBox(
              width: 320,
              child: Builder(builder: _TestRoomPage(() {}).buildBottomActions),
            ),
          ),
        ),
      ),
    ));

    for (final mode in [AppGlassMode.standard, AppGlassMode.off]) {
      settings.glassMode.value = mode;
      controller.followed.value = mode == AppGlassMode.standard;
      await tester.pump();
      final label = controller.followed.value ? '取消关注' : '关注';
      final follow = actionRect(tester, label);
      final refresh = actionRect(tester, '刷新');
      final share = actionRect(tester, '分享');
      expect(follow.left, 8);
      expect(refresh.left - follow.right, 8);
      expect(share.left - refresh.right, 8);
      expect(320 - share.right, 8);
      expect(follow.size, refresh.size);
      expect(share.size, refresh.size);
      expect(tester.getSize(find.text(label)).height,
          tester.getSize(find.text('刷新')).height);
      expect(tester.getBottomLeft(find.byType(Scaffold)).dy - share.bottom, 24);
    }
  });

  testWidgets('wide room actions keep gaps when the copy button is toggled',
      (tester) async {
    Get.put<LiveRoomController>(_TestRoomController(collapsed: false));
    final settings = AppSettingsController.instance;
    settings.glassMode.value = AppGlassMode.standard;
    await tester.pumpWidget(MaterialApp(
      home:
          Scaffold(body: Builder(builder: _TestRoomPage(() {}).buildTabletUI)),
    ));
    expect(find.text('复制播放直链'), findsNothing);
    final right = actionRect(tester, '分享').right;
    settings.playerShowPlayUrl.value = true;
    await tester.pump();
    final copy = actionRect(tester, '复制播放直链');
    expect(actionRect(tester, '关注').left - actionRect(tester, '刷新').right, 8);
    expect(copy.left - actionRect(tester, '分享').right, 8);
    expect(copy.right, right);
  });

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
