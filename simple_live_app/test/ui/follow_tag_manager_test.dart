import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/follow_user/follow_tag_manager.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_page.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _FollowService extends FollowService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> editFollowTags(Iterable<FollowUser> users,
      {Iterable<String> add = const [],
      Iterable<String> remove = const []}) async {
    for (final user in users) {
      final state = user.tags;
      state.edit(
          token: () => 'test-${state.names.length}', add: add, remove: remove);
      user.tags = state;
    }
  }

  @override
  Future<void> reorderFollowTags(int from, int to) async {
    followTagList.insert(to, followTagList.removeAt(from));
  }
}

class _Controller extends FollowUserController {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void filterData() {}

  @override
  void setGroupMode(FollowGroupMode mode) => groupMode.value = mode;

  @override
  Future<void> saveTag(String input, {FollowUserTag? editing}) async {
    if (editing == null) {
      userTagList.add(FollowUserTag(id: input, tag: input, userId: []));
    } else {
      userTagList[userTagList.indexOf(editing)] = editing.copyWith(tag: input);
    }
  }

  @override
  Future<void> setItemTag(FollowUser item, FollowUserTag target) async {
    item.tag = target.tag;
  }

  @override
  Future<void> removeTag(FollowUserTag tag) async {
    userTagList.remove(tag);
  }
}

void main() {
  late _Controller controller;
  late FollowService service;

  setUp(() {
    Get.testMode = true;
    service = Get.put<FollowService>(_FollowService());
    controller = _Controller();
  });
  tearDown(Get.reset);

  Future<void> open(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
          body: TextButton(
        onPressed: () => FollowTagManager.show(controller),
        child: const Text('打开'),
      )),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('批量操作使用玻璃菜单，退出多选后清除已选数量', (tester) async {
    await tester.binding.setSurfaceSize(const Size(340, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Get.put<AppSettingsController>(_Settings());
    Get.put<FollowUserController>(controller);
    await tester.pumpWidget(const GetMaterialApp(home: FollowUserPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('批量管理'));
    await tester.pumpAndSettle();
    controller.batchKeys.add('test');
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')),
        findsOneWidget);
    await tester.tap(find.byTooltip('批量操作'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassOverlaySurface), findsOneWidget);
    expect(find.byType(PopupMenuItem<String>), findsNWidgets(7));
    await tester.tap(find.text('退出多选'));
    await tester.pumpAndSettle();
    expect(controller.batchKeys, isEmpty);
    expect(find.byTooltip('批量操作'), findsNothing);
  });

  testWidgets('sort stays aligned on narrow screens and marks the active order',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Get.put<AppSettingsController>(_Settings());
    Get.put<FollowUserController>(controller);
    await tester.pumpWidget(const GetMaterialApp(home: FollowUserPage()));
    await tester.pumpAndSettle();
    final sort = find.byTooltip('排序');
    for (final label in ['按状态', '按平台', '按标签']) {
      expect(tester.getCenter(find.text(label)).dy,
          closeTo(tester.getCenter(sort).dy, 0.5));
    }
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(find.byType(GlassOverlaySurface), findsOneWidget);
    await tester.tap(find.text('最近观看'));
    await tester.pumpAndSettle();
    expect(controller.followSort.value, FollowSort.watched);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byIcon(Icons.check_rounded)).dy,
        closeTo(tester.getCenter(find.text('最近观看')).dy, 0.5));
  });

  testWidgets('follow toolbar opens management and exposes tag filters',
      (tester) async {
    Get.put<AppSettingsController>(_Settings());
    Get.put<FollowUserController>(controller);
    await controller.saveTag('音乐');
    await tester.pumpWidget(const GetMaterialApp(home: FollowUserPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('按标签'));
    await tester.pumpAndSettle();
    expect(find.text('音乐'), findsOneWidget);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标签管理'));
    await tester.pumpAndSettle();
    expect(find.byType(FollowTagManager), findsOneWidget);
    expect(find.text('新建标签'), findsOneWidget);
  });

  testWidgets('compact empty state and keyboard-safe create and rename',
      (tester) async {
    await open(tester);
    expect(find.textContaining('暂无标签'), findsOneWidget);
    expect(
        tester.getSize(find.byType(GlassOverlaySurface)).height, lessThan(280));
    await tester.tap(find.text('新建标签'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    final dialogRect = tester.getRect(find.byType(AlertDialog));
    expect(dialogRect.left, greaterThanOrEqualTo(0));
    expect(dialogRect.right, lessThanOrEqualTo(340));
    expect(tester.getRect(find.byType(TextFormField)).bottom,
        lessThanOrEqualTo(tester.getRect(find.text('取消')).top));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('标签名不能为空'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('保存')).dy, lessThan(360));
    await tester.enterText(find.byType(TextField), '游戏');
    await tester.tap(find.text('保存'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('游戏'), findsOneWidget);
    expect(find.textContaining('暂无标签'), findsNothing);
    await tester.tap(find.byTooltip('编辑标签'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '音乐');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('音乐'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deletion shows actual membership and requires confirmation',
      (tester) async {
    await controller.saveTag('音乐');
    service.followList.add(FollowUser.fromJson({'id': 'a', 'tag': '音乐'}));
    await open(tester);
    expect(find.text('1 人'), findsOneWidget);
    await tester.tap(find.byTooltip('删除标签'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 位主播'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(controller.userTagList, hasLength(1));
    await tester.tap(find.byTooltip('删除标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('暂无标签'), findsOneWidget);
  });

  testWidgets('long list stays bounded and reorders from a handle',
      (tester) async {
    for (var i = 0; i < 24; i++) {
      await controller.saveTag('标签$i');
    }
    await open(tester);
    expect(tester.getSize(find.byType(GlassOverlaySurface)).height,
        lessThanOrEqualTo(448));
    final drag = await tester
        .startGesture(tester.getCenter(find.byIcon(Icons.drag_handle).first));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(0, 9));
      await tester.pump(const Duration(milliseconds: 32));
    }
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect(controller.userTagList[1].tag, '标签0');
    await tester.drag(find.byType(ReorderableListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('新建标签').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索标签时弹窗避开键盘，收起后恢复且保留选择', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 640);
    addTearDown(tester.view.reset);
    for (var i = 0; i < 20; i++) {
      await controller.saveTag('标签$i');
    }
    final user = FollowUser.fromJson({'id': 'u'});
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    FollowTagManager(controller: controller).pickFor(user);
    await tester.pumpAndSettle();
    final sheet = find.byType(GlassOverlaySurface);
    final search = find.byType(TextField);
    await tester.tap(search);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(sheet).dy, closeTo(340, 0.1));
    expect(tester.getTopLeft(search).dy, greaterThanOrEqualTo(0));
    await tester.enterText(search, '19');
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(sheet).dy, closeTo(340, 0.1));
    await tester.tap(find.text('标签19'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('保存')).dy, lessThan(340));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(sheet).dy, closeTo(640, 0.1));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(user.tagNames, ['标签19']);
  });

  testWidgets('横屏键盘占用大半屏幕时仍可搜索并滚动到保存按钮', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 360);
    addTearDown(tester.view.reset);
    await controller.saveTag('音乐');
    final user = FollowUser.fromJson({'id': 'u'});
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    FollowTagManager(controller: controller).pickFor(user);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 210);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(TextField)).dy,
        lessThanOrEqualTo(150));
    await tester.enterText(find.byType(TextField), '音');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('音乐'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音乐'));
    await tester.ensureVisible(find.text('保存'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('保存')).dy, lessThanOrEqualTo(150));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(user.tagNames, ['音乐']);
  });

  testWidgets(
      'picker keeps changes pending until save and selects newly created tags',
      (tester) async {
    final user = FollowUser.fromJson({'id': 'u'});
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    final manager = FollowTagManager(controller: controller);
    manager.pickFor(user);
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建标签'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '体育');
    await tester.tap(find.text('保存').last);
    await tester.pumpAndSettle();
    expect(user.tag, '全部');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(user.tag, '体育');
    manager.pickFor(user);
    await tester.pumpAndSettle();
    await tester.tap(find.text('体育'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(user.tag, '体育');
  });
  testWidgets('batch tag picker preserves mixed membership until changed',
      (tester) async {
    await controller.saveTag('音乐');
    final first = FollowUser.fromJson({'id': 'a', 'tag': '音乐'});
    final second = FollowUser.fromJson({'id': 'b'});
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    final manager = FollowTagManager(controller: controller);
    manager.pickForItems([first, second]);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isNull);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(first.tagNames, ['音乐']);
    expect(second.tagNames, isEmpty);
    manager.pickForItems([first, second]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('音乐'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(first.tagNames, ['音乐']);
    expect(second.tagNames, ['音乐']);
  });
}
