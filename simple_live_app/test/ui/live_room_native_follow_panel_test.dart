import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_history_search.dart';
import 'package:simple_live_app/modules/live_room/player/native_follow_panel.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';

void main() {
  testWidgets('native follow releases a held row after a status update',
      (tester) async {
    final room = _Room();
    final service = Get.put<FollowService>(_Follows());
    addTearDown(Get.reset);
    final user = _follow('target', live: true);
    service.followList.assignAll([user]);
    service.liveList.assignAll([user]);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NativeLiveRoomFollowList(
          controller: room,
          sidePanelWidth: 420,
          onClose: () {},
          onSelected: (_) {},
        ),
      ),
    ));
    IosNativeList currentList() => tester.widget(find.byType(IosNativeList));
    final id = 'follow:${user.id}';
    expect(currentList().grouped, isFalse);
    final row = currentList().items.singleWhere((row) => row['id'] == id);
    expect(row['holdLabel'], '预览直播');

    currentList().onEvent('follow-mode', 'change', 1);
    await tester.pump();
    expect(room.liveRoomFollowFilterMode.value, 1);
    currentList().onEvent(id, 'holdStart', null);
    expect(room.previewEvents, ['begin:target:420.0']);

    service.liveList.clear();
    user.liveStatus.value = 1;
    await tester.pump();
    expect(currentList().items.where((row) => row['id'] == id), isEmpty);
    currentList().onEvent(id, 'holdEnd', null);
    expect(room.previewEvents, ['begin:target:420.0', 'end']);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(room.previewEvents.last, 'finish');
  });

  testWidgets('native follow applies tag filters and cancels preview',
      (tester) async {
    final room = _Room();
    final service = Get.put<FollowService>(_Follows());
    addTearDown(Get.reset);
    final work = _follow('target', live: true)..tag = '工作';
    service.followList.assignAll([work, _follow('other', live: false)]);
    service.followTagList.add(FollowUserTag(id: 'work', tag: '工作', userId: []));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NativeLiveRoomFollowList(
          controller: room,
          onClose: () {},
          onSelected: (_) {},
        ),
      ),
    ));
    IosNativeList currentList() => tester.widget(find.byType(IosNativeList));
    currentList().onEvent('tags', 'tap', null);
    await tester.pump();
    expect(currentList().title, '按标签筛选');
    currentList().onEvent('tag:work', 'tap', null);
    await tester.pump();
    final id = 'follow:${work.id}';
    expect(
      currentList()
          .items
          .where((row) => (row['id'] as String).startsWith('follow:'))
          .map((row) => row['id']),
      [id],
    );
    currentList().onEvent(id, 'holdStart', null);
    currentList().onEvent(id, 'holdCancel', null);
    expect(room.previewEvents, ['begin:target:null', 'finish']);
  });

  test('room history matches host, room, and platform', () {
    final history = History(
      id: 'douyu_507',
      roomId: '507',
      siteId: Constant.kDouyu,
      userName: 'Streamer',
      face: '',
      updateTime: DateTime(2024),
    );
    for (final query in ['  STREAMER ', '507', 'douyu', '斗鱼', '']) {
      expect(matchesLiveRoomHistory(history, query), isTrue, reason: query);
    }
    expect(matchesLiveRoomHistory(history, 'unknown'), isFalse);
  });
}

FollowUser _follow(String room, {required bool live}) => FollowUser(
      id: 'bilibili_$room',
      roomId: room,
      siteId: Constant.kBiliBili,
      userName: room,
      face: '',
      addTime: DateTime(2024),
    )..liveStatus.value = live ? 2 : 1;

class _Room extends Fake implements LiveRoomController {
  final previewEvents = <String>[];
  @override
  final liveRoomFollowFilterMode = 0.obs;
  @override
  Site get site => Sites.allSites[Constant.kBiliBili]!;
  @override
  String get roomId => 'current';

  @override
  List<FollowUser> followUsersByFilterMode(int filterMode) => filterMode == 1
      ? FollowService.instance.liveList.toList()
      : FollowService.instance.followList.toList();

  @override
  bool startFollowHoldPreview(FollowUser follow,
      {double? nativeSidePanelWidth}) {
    previewEvents.add('begin:${follow.roomId}:$nativeSidePanelWidth');
    return true;
  }

  @override
  void endFollowHoldPreview() => previewEvents.add('end');

  @override
  void finishNativeFollowPreviewPanel() => previewEvents.add('finish');

  @override
  Widget buildFollowUserSelection({
    required VoidCallback onClose,
    ScrollController? scrollController,
    ValueChanged<FollowUser>? onSelected,
    bool liveOnly = false,
    bool enableHoldPreview = false,
    bool shrinkWrap = false,
  }) =>
      const SizedBox.shrink();
}

class _Follows extends FollowService {
  @override
  // Keep production refresh timers out of the widget tests.
  // ignore: must_call_super
  void onInit() {}

  @override
  void onClose() {}
}
