import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_tv_app/services/db_service.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';

const host = '12345678901234567890abcd';
const oldRoom = '12345678';
const nextRoom = '87654321';

LiveRoomDetail detail(String room, {String? owner = host, bool live = true}) =>
    LiveRoomDetail(
        roomId: room,
        title: '直播',
        cover: '',
        userName: '主播',
        userAvatar: '',
        online: 0,
        status: live,
        url: '',
        data: XiaohongshuRoomSnapshot(
            roomId: room,
            title: '直播',
            cover: '',
            userName: '主播',
            userAvatar: '',
            online: 0,
            live: live,
            liveStatus: live ? 'success' : 'end',
            roomStatus: live ? 1 : 0,
            streams: [],
            url: '',
            hostId: owner));

class _Provider extends XiaohongshuSite {
  final pending = Completer<LiveRoomDetail>();
  String? requested;
  @override
  Future<LiveRoomDetail> getRoomDetail(
      {required String roomId, String? hostId}) {
    requested = hostId;
    return pending.future;
  }
}

void main() {
  late FollowUser item;
  late Box<FollowUser> box;
  late FollowUserService service;
  late _Provider provider;
  setUpAll(() => Hive.registerAdapter(FollowUserAdapter()));
  setUp(() async {
    Get.testMode = true;
    box = await Hive.openBox<FollowUser>('tv_xhs', bytes: Uint8List(0));
    Get.put<DBService>(DBService()..followBox = box);
    service = FollowUserService();
    provider = _Provider();
    item = FollowUser.fromJson({
      'siteId': 'xiaohongshu',
      'roomId': oldRoom,
      'isSpecialFollow': true,
      'xiaohongshuHostId': host.toUpperCase(),
      'tag': '游戏',
    });
    await box.put(item.id, item);
  });
  tearDown(() async {
    await box.close();
    Get.reset();
  });

  test('a verified live host moves exactly one TV follow with pin and tags',
      () async {
    provider.pending.complete(detail(nextRoom));
    final state = await service.refreshXiaohongshuFollow(item, provider);
    expect(state, LiveStatusState.live);
    expect(provider.requested, host);
    expect(box.keys, ['xiaohongshu_$nextRoom']);
    expect(item.isSpecialFollow, isTrue);
    expect(item.tagNames, contains('游戏'));
    expect(FollowUser.fromJson(item.toJson()).xiaohongshuHostId, host);
    expect(MultiRoomItem.fromFollow(item).xiaohongshuHostId, host);
    expect(item.liveStatus.value, 2);
  });

  test(
      'host conflict, absent id and unconfirmed moves preserve original follow',
      () async {
    for (final incoming in [
      detail(nextRoom, owner: '000000000000000000000000'),
      detail(nextRoom, owner: null),
      detail(nextRoom, live: false),
    ]) {
      expect(
          await service.refreshXiaohongshuFollow(item, provider,
              verifiedDetail: incoming),
          LiveStatusState.unknown);
      expect(box.keys, ['xiaohongshu_$oldRoom']);
      expect(item.roomId, oldRoom);
      expect(item.liveStatus.value, 0);
    }
    expect(
        await service.refreshXiaohongshuFollow(item, provider,
            verifiedDetail: detail(oldRoom, live: false)),
        LiveStatusState.offline);
    expect(item.liveStatus.value, 1);
  });

  test('late lookup cannot restore a deleted local follow', () async {
    final pending = service.refreshXiaohongshuFollow(item, provider);
    await box.delete(item.id);
    provider.pending.complete(detail(nextRoom));
    expect(await pending, LiveStatusState.unknown);
    expect(box.isEmpty, isTrue);
  });

  test('an old account response cannot replace the current TV follow',
      () async {
    final pending = service.refreshXiaohongshuFollow(item, provider);
    provider.cookie = 'account=other';
    provider.pending.complete(detail(nextRoom));
    expect(await pending, LiveStatusState.unknown);
    expect(box.keys, ['xiaohongshu_$oldRoom']);
  });

  test('failed lookup and an occupied destination cannot overwrite TV follows',
      () async {
    final pending = service.refreshXiaohongshuFollow(item, provider);
    provider.pending.completeError(TimeoutException('fixture'));
    expect(await pending, LiveStatusState.unknown);
    final other =
        FollowUser.fromJson({'siteId': 'xiaohongshu', 'roomId': nextRoom});
    await box.put(other.id, other);
    expect(
        await service.refreshXiaohongshuFollow(item, provider,
            verifiedDetail: detail(nextRoom)),
        LiveStatusState.unknown);
    expect(box.get(other.id), same(other));
    expect(item.roomId, oldRoom);
  });
}
