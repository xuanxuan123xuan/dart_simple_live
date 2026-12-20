import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';

class _TestAppSettingsController extends AppSettingsController {
  @override
  // The sort tests do not need local storage initialization.
  // ignore: must_call_super
  void onInit() {}
}

FollowUser _follow({
  required String name,
  required DateTime addTime,
  bool special = false,
  bool? pinned,
  int specialOrder = 0,
  int liveStatus = 1,
}) {
  final item = FollowUser(
    id: name,
    roomId: name,
    siteId: 'test',
    userName: name,
    face: '',
    addTime: addTime,
    isSpecialFollow: special,
    pinOverride: pinned,
    specialFollowOrder: specialOrder,
  );
  item.liveStatus.value = liveStatus;
  return item;
}

void main() {
  setUp(() {
    Get.put<AppSettingsController>(_TestAppSettingsController());
  });

  tearDown(Get.reset);

  test('live special follows form an ordered pinned group', () {
    final service = FollowUserService();
    final now = DateTime(2026, 1, 1);
    final items = [
      _follow(
        name: 'normal-live',
        addTime: now.add(const Duration(minutes: 4)),
        liveStatus: 2,
      ),
      _follow(
        name: 'pinned-live',
        addTime: now.add(const Duration(minutes: 5)),
        pinned: true,
        specialOrder: 2,
        liveStatus: 2,
      ),
      _follow(
        name: 'special-second',
        addTime: now.add(const Duration(minutes: 3)),
        special: true,
        specialOrder: 1,
        liveStatus: 2,
      ),
      _follow(
        name: 'special-first',
        addTime: now.add(const Duration(minutes: 2)),
        special: true,
        specialOrder: 0,
        liveStatus: 2,
      ),
      _follow(
        name: 'special-offline',
        addTime: now.add(const Duration(minutes: 1)),
        special: true,
      ),
      _follow(
        name: 'normal-offline',
        addTime: now,
      ),
    ]..sort(service.compareFollowUsers);

    expect(
      items.map((item) => item.userName).toList(),
      [
        'special-first',
        'special-second',
        'pinned-live',
        'normal-live',
        'special-offline',
        'normal-offline',
      ],
    );
  });

  test('an offline or unknown pin cannot displace a newer follow', () {
    final service = FollowUserService();
    final special = _follow(
      name: 'special',
      addTime: DateTime(2026, 1, 1),
      special: true,
      liveStatus: 0,
    );
    final normal = _follow(name: 'normal', addTime: DateTime(2026, 1, 2));
    final live = _follow(
      name: 'live',
      addTime: DateTime(2026, 1, 3),
      liveStatus: 2,
    );
    service.allList.assignAll([special, normal, live]);
    for (final status in [0, 1, 2, 1]) {
      special.liveStatus.value = status;
      service.sortList();
      expect(service.pinnedFollowList, [special]);
      expect(service.allList,
          status == 2 ? [special, live, normal] : [live, normal, special]);
    }
  });

  test('special follows join at the end and manual pins survive star changes',
      () {
    final service = FollowUserService();
    final manual = _follow(name: 'manual', addTime: DateTime(2026, 1, 1));
    final special = _follow(name: 'special', addTime: DateTime(2026, 1, 2));
    final users = service.allList..assignAll([manual, special]);
    manual.setPinned(true, users);
    special.setSpecialFollow(true, users);
    manual.setSpecialFollow(true, users);
    manual.setSpecialFollow(false, users);
    expect(service.pinnedFollowList, [manual, special]);
    special.setPinned(false, users);
    final restored = FollowUser.fromJson(special.toJson());
    expect(restored.inPinnedSequence, isFalse);
    expect(restored.isSpecialFollow, isTrue);
    expect(FollowUser.fromJson(manual.toJson()).inPinnedSequence, isTrue);
    special.setSpecialFollow(false, users);
    special.setSpecialFollow(true, users);
    expect(service.pinnedFollowList, [manual, special]);
  });

  test('normal follows retain the existing live-first ordering', () {
    final service = FollowUserService();
    final now = DateTime(2026, 1, 1);
    final items = [
      _follow(
        name: 'older-live',
        addTime: now,
        liveStatus: 2,
      ),
      _follow(
        name: 'newer-live',
        addTime: now.add(const Duration(minutes: 1)),
        liveStatus: 2,
      ),
      _follow(
        name: 'offline',
        addTime: now.add(const Duration(minutes: 2)),
      ),
    ]..sort(service.compareFollowUsers);

    expect(
      items.map((item) => item.userName).toList(),
      ['newer-live', 'older-live', 'offline'],
    );
  });
}
