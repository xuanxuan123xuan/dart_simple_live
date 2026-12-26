import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_app/services/xiaohongshu_host_id.dart';

/// Keeps share-link metadata scoped to the room that supplied it.
class LiveRoomDetailLoader {
  LiveRoomDetailLoader({
    required LiveSite site,
    required String roomId,
    String? douyinSecUserId,
    String? xiaohongshuHostId,
  }) {
    final secUserId = douyinSecUserId?.trim();
    if (site is DouyinSite && secUserId != null && secUserId.isNotEmpty) {
      _douyinSite = site;
      _douyinRoomId = roomId;
      _douyinSecUserId = secUserId;
    }
    final hostId = normalizeXiaohongshuHostId(xiaohongshuHostId);
    if (site is XiaohongshuSite && hostId != null) {
      _xiaohongshuSite = site;
      _xiaohongshuHostId = hostId;
      _xiaohongshuRoomId = roomId;
    }
  }

  DouyinSite? _douyinSite;
  String? _douyinRoomId;
  String? _douyinSecUserId;
  XiaohongshuSite? _xiaohongshuSite;
  String? _xiaohongshuHostId;
  String? _xiaohongshuRoomId;
  int _requestRevision = 0;

  void clearDouyinShareContext() {
    _douyinSite = null;
    _douyinRoomId = null;
    _douyinSecUserId = null;
  }

  void clearShareContext() {
    _requestRevision++;
    clearDouyinShareContext();
    _xiaohongshuRoomId = null;
    _xiaohongshuSite = null;
    _xiaohongshuHostId = null;
  }

  String? get xiaohongshuHostId => _xiaohongshuHostId;

  Future<LiveRoomDetail> load({
    required LiveSite site,
    required String roomId,
    KuaishouRequestSource? source,
    String? xiaohongshuHostId,
  }) async {
    if (site is! DouyinSite ||
        !identical(site, _douyinSite) ||
        roomId != _douyinRoomId) {
      clearDouyinShareContext();
    }
    if (site is XiaohongshuSite) {
      final suppliedHostId = normalizeXiaohongshuHostId(xiaohongshuHostId);
      if (suppliedHostId != null ||
          !identical(site, _xiaohongshuSite) ||
          roomId != _xiaohongshuRoomId) {
        _xiaohongshuSite = site;
        _xiaohongshuRoomId = roomId;
        _xiaohongshuHostId = suppliedHostId;
      }
    } else {
      _xiaohongshuSite = null;
      _xiaohongshuRoomId = null;
      _xiaohongshuHostId = null;
    }
    final revision = ++_requestRevision;
    final secUserId = _douyinSecUserId;
    final hostId = _xiaohongshuHostId;
    Future<LiveRoomDetail> fetch() => site is DouyinSite
        ? site.getRoomDetail(roomId: roomId, secUserId: secUserId)
        : site is XiaohongshuSite
            ? site.getRoomDetail(roomId: roomId, hostId: hostId)
            : site.getRoomDetail(roomId: roomId);

    final detail = await (source == null
        ? fetch()
        : KuaishouRequestTrace.run(source, fetch));
    if (revision != _requestRevision) return detail;
    if (detail.roomId != roomId &&
        identical(site, _douyinSite) &&
        roomId == _douyinRoomId) {
      clearDouyinShareContext();
    }
    if (site is XiaohongshuSite) {
      final snapshot = detail.data;
      final resolvedHostId = snapshot is XiaohongshuRoomSnapshot
          ? normalizeXiaohongshuHostId(snapshot.hostId)
          : null;
      final hostMatches = hostId == null || hostId == resolvedHostId;
      final verifiedRoom = detail.roomId == roomId ||
          (detail.resolvedLiveStatus == LiveStatusState.live &&
              resolvedHostId != null &&
              snapshot is XiaohongshuRoomSnapshot &&
              snapshot.live &&
              snapshot.roomId == detail.roomId);
      final retainedHostId =
          resolvedHostId?.isNotEmpty == true ? resolvedHostId : hostId;
      if (hostMatches && verifiedRoom) {
        _xiaohongshuSite = site;
        _xiaohongshuHostId = retainedHostId;
        _xiaohongshuRoomId = detail.roomId;
      }
    }
    return detail;
  }
}
