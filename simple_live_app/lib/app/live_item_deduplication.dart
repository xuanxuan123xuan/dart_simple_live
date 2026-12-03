import 'package:simple_live_core/simple_live_core.dart';

/// Live item IDs are only comparable within the same platform.
List<T> uniqueLiveItems<T>(Iterable<T> items, Set<String> seenRoomIds) {
  return items.where((item) {
    final id = switch (item) {
      LiveRoomItem value => value.roomId.trim(),
      LiveAnchorItem value => value.roomId.trim(),
      _ => '',
    };
    return id.isEmpty || seenRoomIds.add(id);
  }).toList();
}
