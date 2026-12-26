import 'package:simple_live_core/simple_live_core.dart';
import 'site_registry.dart';

/// Native AVPlayer is only guaranteed to support HLS. We do not label FLV
/// links as playable even when they carry authentication query parameters.
bool isHlsUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !['https', 'http'].contains(uri.scheme.toLowerCase()) ||
      uri.host.isEmpty) {
    return false;
  }
  return classifyLiveStreamProtocol(value) == LiveStreamProtocol.hls;
}

List<String> hlsOnly(LivePlayUrl source) =>
    source.urls.where(isHlsUrl).toSet().toList(growable: false);

class ResolvedRoom {
  const ResolvedRoom({
    required this.reference,
    required this.site,
    required this.detail,
    required this.qualities,
  });
  final RoomRef reference;
  final LiveSite site;
  final LiveRoomDetail detail;
  final List<LivePlayQuality> qualities;
}

Future<ResolvedRoom> resolveRoom(RoomRef ref, {LiveSite? provider}) async {
  final site = provider ?? SiteRegistry.instance.get(ref.provider);
  final detail = site is XiaohongshuSite
      ? await site.getRoomDetail(
          roomId: ref.roomId.trim(), hostId: ref.xiaohongshuHostId)
      : await site.getRoomDetail(roomId: ref.roomId.trim());
  final reference = RoomRef.fromDetail(ref.provider, detail);
  if (site is XiaohongshuSite &&
      (detail.resolvedLiveStatus == LiveStatusState.unknown ||
          (ref.xiaohongshuHostId != null &&
              ref.xiaohongshuHostId != reference.xiaohongshuHostId))) {
    throw const RoomUnavailable('暂无法确认主播身份或开播状态，请稍后重试');
  }
  if (detail.resolvedLiveStatus == LiveStatusState.offline) {
    throw const RoomUnavailable('主播未开播');
  }
  final qualities = await site.getPlayQualites(detail: detail);
  if (site is XiaohongshuSite) {
    // The XHS provider groups local variants, so this does not probe media URLs.
    final playable = <LivePlayQuality>[];
    for (final quality in qualities) {
      final urls = await site.getPlayUrls(detail: detail, quality: quality);
      if (hlsOnly(urls).isNotEmpty) playable.add(quality);
    }
    if (playable.isEmpty) {
      throw const RoomUnavailable('当前直播间没有可供 Apple TV 播放的 HLS 线路');
    }
    return ResolvedRoom(
        reference: reference, site: site, detail: detail, qualities: playable);
  }
  if (qualities.isEmpty) throw const RoomUnavailable('直播间没有返回任何清晰度');
  return ResolvedRoom(
    reference: reference,
    site: site,
    detail: detail,
    qualities: qualities,
  );
}

class RoomUnavailable implements Exception {
  const RoomUnavailable(this.message);
  final String message;
}

String playbackFailureHint(List<String> urls) {
  if (urls.isEmpty) return '平台没有返回播放地址';
  final protocols = urls.map(classifyLiveStreamProtocol).toSet();
  if (protocols.contains(LiveStreamProtocol.flv)) {
    return '平台仅返回 FLV，当前 tvOS 原生 AVPlayer 不支持 HTTP-FLV。'
        '请等待接入 FLV 播放后端，或使用 HLS 线路。';
  }
  return '没有可供 AVPlayer 播放的 HLS 线路，返回协议：'
      '${protocols.map((e) => e.label).join(', ')}';
}
