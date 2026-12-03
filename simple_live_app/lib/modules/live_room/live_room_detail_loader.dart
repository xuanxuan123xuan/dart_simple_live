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
    }
  }

  DouyinSite? _douyinSite;
  String? _douyinRoomId;
  String? _douyinSecUserId;
  XiaohongshuSite? _xiaohongshuSite;
  String? _xiaohongshuHostId;

  void clearDouyinShareContext() {
    _douyinSite = null;
    _douyinRoomId = null;
    _douyinSecUserId = null;
  }

  void clearShareContext() {
    clearDouyinShareContext();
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
    final suppliedHostId = normalizeXiaohongshuHostId(xiaohongshuHostId);
    if (site is XiaohongshuSite && suppliedHostId != null) {
      _xiaohongshuSite = site;
      _xiaohongshuHostId = suppliedHostId;
    }
    if (site is! DouyinSite &&
        site is! XiaohongshuSite &&
        (_douyinSite != null || _xiaohongshuSite != null)) {
      clearShareContext();
    }
    if (site is DouyinSite &&
        (!identical(site, _douyinSite) || roomId != _douyinRoomId)) {
      clearDouyinShareContext();
    }
    if (site is DouyinSite && _xiaohongshuSite != null) {
      _xiaohongshuSite = null;
      _xiaohongshuHostId = null;
    }
    if (site is XiaohongshuSite && _douyinSite != null) {
      clearDouyinShareContext();
    }
    if (site is XiaohongshuSite && !identical(site, _xiaohongshuSite)) {
      _xiaohongshuSite = site;
      _xiaohongshuHostId = null;
    }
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
      if (resolvedHostId != null) {
        _xiaohongshuSite = site;
        _xiaohongshuHostId = resolvedHostId;
      }
    }
    return detail;
  }
}
