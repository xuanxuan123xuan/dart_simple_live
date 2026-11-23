import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/services/signalr_service.dart';

RoomUser _user({
  String connectionId = 'receiver',
  String platform = 'tv',
  String app = 'Simple Live TV',
  String version = '1.8.0',
  bool isSelf = false,
}) =>
    RoomUser(
      connectionId: connectionId,
      shortId: connectionId,
      platform: platform,
      app: app,
      version: version,
      isSelf: isSelf,
    );

void main() {
  group('remote account credential target compatibility', () {
    test('allows every current client platform as a receiver', () {
      expect(
        RemoteSyncRoomController.hasAccountTargets([
          _user(version: '1.8.0'),
          _user(connectionId: 'receiver-2', version: '1.9.2'),
        ]),
        isTrue,
      );
      expect(
        RemoteSyncRoomController.hasAccountTargets([
          _user(platform: 'windows', version: '1.8.0'),
        ]),
        isTrue,
      );
      expect(
        RemoteSyncRoomController.hasAccountTargets([
          _user(platform: 'android', app: 'Simple Live'),
        ]),
        isTrue,
      );
    });

    test('does not count the sending device as a receiver', () {
      expect(
        RemoteSyncRoomController.hasAccountTargets([
          _user(isSelf: true),
          _user(),
        ]),
        isTrue,
      );
      expect(
        RemoteSyncRoomController.hasAccountTargets([
          _user(isSelf: true),
        ]),
        isFalse,
      );
      expect(
        RemoteSyncRoomController.hasAccountTargets(const []),
        isFalse,
      );
    });
  });
}
