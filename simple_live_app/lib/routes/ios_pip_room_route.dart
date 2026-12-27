import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';

/// On iOS the system window can outlive the route that started playback.
/// The binding opts out of Get's automatic deletion. This scope releases
/// the controller on ordinary exits or hands it to PiP on a successful pop.
class IosPipRoomRoute extends StatefulWidget {
  const IosPipRoomRoute({required this.child, super.key});

  final Widget child;

  static LiveRoomController? get _current =>
      Get.isRegistered<LiveRoomController>()
          ? Get.find<LiveRoomController>()
          : null;

  static bool isDetachedRoom(String siteId, String roomId) {
    final room = _current;
    return room != null &&
        room.onDetachedPipEnded != null &&
        room.site.id == siteId &&
        room.roomId == roomId;
  }

  static Future<dynamic>? openDetached({bool replace = false}) {
    final room = _current;
    if (room == null || room.onDetachedPipEnded == null) return null;
    final navigate = replace ? Get.offNamed : Get.toNamed;
    return navigate(
      RoutePath.kLiveRoomDetail,
      arguments: {'site': room.site},
      parameters: {'roomId': room.roomId},
    );
  }

  static void closeDetached() {
    final room = _current;
    if (room == null || room.onDetachedPipEnded == null) return;
    room.onDetachedPipEnded = null;
    _release(room);
  }

  static void _release(LiveRoomController room) {
    if (identical(_current, room)) {
      Get.delete<LiveRoomController>(force: true);
    }
  }

  /// Called before allocating another player, including on system restore.
  static LiveRoomController? takeDetached(String siteId, String roomId) {
    if (!isDetachedRoom(siteId, roomId)) {
      closeDetached();
      return null;
    }
    final room = _current!;
    room.onDetachedPipEnded = null;
    room.initPlaybackDisplayLease();
    room.setPlaybackKeepScreenAwake(room.player.state.playing);
    unawaited(room.stopIosPip());
    return room;
  }

  static void _detach(LiveRoomController room, Future<void> popped) {
    // A stop can arrive during the back animation. Wait for the old page
    // (including its video GlobalKey) to unmount before restoring it.
    void ended(bool restore) async {
      await popped;
      if (room.onDetachedPipEnded != ended || !identical(_current, room)) {
        return;
      }
      if (!restore || openDetached() == null) closeDetached();
    }

    room.onDetachedPipEnded = ended;
    room.danmakuController = null;
    unawaited(room.releasePlaybackDisplayLease());
  }

  @override
  State<IosPipRoomRoute> createState() => _IosPipRoomRouteState();
}

class _IosPipRoomRouteState extends State<IosPipRoomRoute> {
  final room = Get.find<LiveRoomController>();
  bool handedOff = false;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)!;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && room.iosPipActive.value && !handedOff) {
          handedOff = true;
          IosPipRoomRoute._detach(room, route.completed);
        }
      },
      child: widget.child,
    );
  }

  @override
  void dispose() {
    if (!handedOff) IosPipRoomRoute._release(room);
    super.dispose();
  }
}
