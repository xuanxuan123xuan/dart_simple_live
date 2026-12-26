import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/history.dart';

bool matchesLiveRoomHistory(History entry, String query) {
  final keyword = query.trim().toLowerCase();
  if (keyword.isEmpty) return true;
  final platform = Sites.allSites[entry.siteId]?.name ?? entry.siteId;
  return [entry.userName, entry.roomId, entry.siteId, platform]
      .any((value) => value.toLowerCase().contains(keyword));
}
