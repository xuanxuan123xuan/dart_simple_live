import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/services/current_room_service.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void setFollowGroupSelection(
      {required String mode, required String groupId}) {
    followGroupMode.value = mode;
    followSelectedGroupId.value = groupId;
  }
}

class _Offline extends FollowService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> refreshVisiblePreviews(Iterable<FollowUser> pageItems,
      {bool force = false}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late DBService db;
  late FollowService service;
  late FollowUserController controller;
  late AppSettingsController settings;

  setUpAll(() {
    Hive.registerAdapter(FollowUserTagAdapter());
    Hive.registerAdapter(FollowUserAdapter());
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('follow_tag_test');
    Hive.init(dir.path);
    Get.testMode = true;
    db = Get.put(DBService());
    db.tagBox = await Hive.openBox<FollowUserTag>('tags');
    db.followBox = await Hive.openBox<FollowUser>('users');
    service = Get.put<FollowService>(_Offline());
    settings = Get.put<AppSettingsController>(_Settings());
    Get.put(CurrentRoomService());
    controller = FollowUserController();
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('legacy keys migrate in order, keeping newer edits across restarts',
      () async {
    await db.tagBox.putAll({
      0: FollowUserTag(id: 'b', tag: '旧名', userId: []),
      1: FollowUserTag(id: 'a', tag: '游戏', userId: []),
      'b': FollowUserTag(id: 'b', tag: '音乐', userId: ['u']),
      'c': FollowUserTag(id: 'c', tag: '体育', userId: []),
    });
    await db.migrateFollowTagOrder();
    await db.migrateFollowTagOrder();
    expect(db.tagBox.keys, unorderedEquals(['a', 'b', 'c']));
    expect(db.getFollowTagList().map((tag) => tag.tag), ['音乐', '游戏', '体育']);
    expect(db.getFollowTagList().first.userId, ['u']);
    service.getAllTagList();
    await service.reorderFollowTags(0, 2);
    await controller.saveTag('新标签');
    await controller.saveTag('改名', editing: controller.userTagList[2]);
    await controller.removeTag(controller.userTagList[1]);
    await db.tagBox.close();
    db.tagBox = await Hive.openBox<FollowUserTag>('tags');
    service.getAllTagList();
    expect(controller.userTagList.map((t) => t.tag), ['游戏', '改名', '新标签']);
    expect(db.tagBox.keys, everyElement(isA<String>()));
    expect(db.tagBox.get('b')!.tag, '改名');
    expect(db.tagBox.containsKey('c'), isFalse);
    expect(FollowUserTag.fromJson(db.tagBox.get('b')!.toJson()).sortIndex, 2);
  });

  test('tag selection follows renames and clears on delete without unfollowing',
      () async {
    final a = FollowUser.fromJson({'id': 'a', 'userName': 'Alice'});
    final b = FollowUser.fromJson({'id': 'b', 'userName': 'Bob'});
    await db.addFollows([a, b]);
    service.followList.assignAll([a, b]);
    await controller.saveTag(' 游戏 ');
    await controller.saveTag('音乐');
    expect(controller.validateTagName('未确认'), isNotNull);
    expect(controller.validateTagName(' 游戏 '), isNotNull);
    await controller.setItemTag(a, controller.userTagList.first);
    controller.setGroupMode(FollowGroupMode.tag);
    controller.setGroupOption(controller.groupOptions[1]);
    final id = controller.selectedGroupId.value;
    expect(settings.followGroupMode.value, 'tag');
    expect(controller.list, [a]);
    await controller.saveTag('新名字', editing: controller.userTagList.first);
    expect(controller.list, [a]);
    expect(a.tag, '新名字');
    expect(controller.selectedGroupId.value, id);
    await controller.setItemTag(a, controller.userTagList.last);
    expect(controller.list, isEmpty);
    expect(controller.userTagList.first.userId, isEmpty);
    await controller.setItemTag(a, controller.userTagList.first);
    controller.userTagList.first.userId.add(b.id);
    await controller.setItemTag(b, controller.userTagList.last);
    await controller.removeTag(controller.userTagList.first);
    expect(settings.followSelectedGroupId.value, 'all');
    expect(controller.list, unorderedEquals([a, b]));
    expect(db.followBox.get(a.id)!.tag, '全部');
    expect(db.followBox.get(b.id)!.tag, '音乐');
  });
}
