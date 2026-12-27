import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_group_bar.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_page.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Service extends FollowService {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _Controller extends FollowUserController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  tearDown(Get.reset);

  for (final (platform, width, scale) in [
    (TargetPlatform.iOS, 1194.0, 1.0),
    (TargetPlatform.iOS, 320.0, 2.0),
    (TargetPlatform.android, 320.0, 1.0),
    (TargetPlatform.windows, 1280.0, 1.0),
    (TargetPlatform.macOS, 960.0, 1.2),
    (TargetPlatform.linux, 600.0, 1.0),
  ]) {
    testWidgets('$platform width $width keeps equal height and sort after tags',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      FollowSort? selected;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FollowGroupBar(
                group: FollowGroupMode.tag,
                sort: FollowSort.name,
                onGroupChanged: (_) {},
                onSortChanged: (value) => selected = value,
              ),
            ),
          ),
        ),
      ));
      final sort = find.byTooltip('排序');
      final bounds = tester.getRect(sort);
      expect(bounds.height, greaterThanOrEqualTo(44));
      var right = 0.0;
      for (final label in ['按状态', '按平台', '按标签']) {
        final button =
            find.ancestor(of: find.text(label), matching: find.byType(InkWell));
        final rect = tester.getRect(button);
        expect(rect.left, greaterThanOrEqualTo(right - .01));
        expect(rect.top, closeTo(bounds.top, .01));
        expect(rect.bottom, closeTo(bounds.bottom, .01));
        right = rect.right;
      }
      expect(bounds.left, closeTo(right, .01));
      expect(tester.getCenter(find.byIcon(Icons.sort)).dy, bounds.center.dy);
      final popup = tester.widget<PopupMenuButton<FollowSort>>(
          find.byType(PopupMenuButton<FollowSort>));
      expect(popup.borderRadius,
          const BorderRadius.all(Radius.circular(16)));
      await tester.tap(sort);
      await tester.pumpAndSettle();
      expect(find.byType(GlassOverlaySurface), findsOneWidget);
      expect(tester.getCenter(find.byIcon(Icons.check_rounded)).dy,
          closeTo(tester.getCenter(find.text('名称')).dy, .5));
      await tester.tap(find.text('关注时间'));
      await tester.pumpAndSettle();
      expect(selected, FollowSort.followed);
    });
  }

  testWidgets('批量操作沿用更多菜单，未选中主播时禁用编辑和取消关注', (tester) async {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
    Get.put<FollowService>(_Service());
    Get.put<FollowUserController>(_Controller());
    await tester.pumpWidget(const GetMaterialApp(home: FollowUserPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassOverlaySurface), findsOneWidget);
    await tester.tap(find.text('批量管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('批量操作'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassOverlaySurface), findsOneWidget);
    final items = tester
        .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>));
    expect(items.where((item) => item.enabled).map((item) => item.value),
        ['all', 'invert', 'exit']);
    await tester.tap(find.text('退出多选'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('批量操作'), findsNothing);
  });
}
