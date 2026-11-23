import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/services/signalr_service.dart';

RoomUser _user({
  String connectionId = 'receiver',
  bool isSelf = false,
}) =>
    RoomUser(
      connectionId: connectionId,
      shortId: connectionId,
      platform: 'ohos',
      app: 'Simple Live',
      version: '26.4.4',
      isSelf: isSelf,
    );

void main() {
  group('remote account credential target compatibility', () {
    test('allows any connected receiver', () {
      expect(
        RemoteSyncRoomController.hasAccountTargets([_user()]),
        isTrue,
      );
    });

    test('does not count the sending device as a receiver', () {
      expect(
        RemoteSyncRoomController.hasAccountTargets([_user(isSelf: true)]),
        isFalse,
      );
      expect(
        RemoteSyncRoomController.hasAccountTargets(const []),
        isFalse,
      );
    });
  });
}
