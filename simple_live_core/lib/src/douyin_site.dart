import 'dart:convert';
import 'dart:math';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/douyin_partition_images.dart';
import 'package:simple_live_core/src/scripts/douyin_sign.dart';

typedef DouyinAbogusSigner = String Function(String url, String userAgent);

const Map<String, String> _douyinPartitionImagesByName = {
  '射击游戏':
      'https://i0.hdslb.com/bfs/live/34de48c290b2565ed9d5dbf1dba56105788040f6.png',
  '竞技游戏':
      'https://i0.hdslb.com/bfs/vc/0e808167886ad2299971ea49aade69b3663db9b9.png',
  '单机游戏':
      'https://i0.hdslb.com/bfs/vc/edb636ee59f902e3134a2790545045bddd70978e.png',
  '棋牌游戏':
      'https://i0.hdslb.com/bfs/live/4d76208f31b3bc020c633e39cdc5c465a7075b50.png',
  '休闲益智':
      'https://i0.hdslb.com/bfs/live/167020f7bf38360f127f4612e82dc25674f0040c.png',
  '角色扮演':
      'https://i0.hdslb.com/bfs/vc/32a5b7da3e79feb394f538c9d95a858fea97b113.png',
  '策略卡牌':
      'https://i0.hdslb.com/bfs/vc/ce83319ab4ebc2f0c357fc101f20c785c655f9e6.png',
  'CS2':
      'https://i0.hdslb.com/bfs/live/34de48c290b2565ed9d5dbf1dba56105788040f6.png',
  '绝地求生':
      'https://i0.hdslb.com/bfs/vc/43ca83fdcd10505eaeef1b76cf8ce642a53b94da.png',
};

const List<List<String>> _douyinPartitionImageNameAliases = [
  ['CSGO', 'CS:GO', 'CS2', '反恐精英2'],
  ['PUBG', '绝地求生'],
  ['LOL', '英雄联盟'],
  ['DOTA2', 'DOTA 2', '刀塔2'],
  ['VALORANT', '无畏契约'],
  ['APEX', 'Apex英雄', 'APEX英雄'],
];

enum DouyinSearchAuthFailureReason {
  missingCookie,
  onlyTtwid,
  incompleteCookie,
  expired,
  rejected,
  challenge,
}

class DouyinSearchAuthError extends CoreError {
  DouyinSearchAuthError(this.reason)
      : super(
          _messageFor(reason),
          kind: CoreErrorKind.search,
        );

  final DouyinSearchAuthFailureReason reason;

  static const int platformStatusCode = 2483;

  static String _messageFor(DouyinSearchAuthFailureReason reason) {
    switch (reason) {
      case DouyinSearchAuthFailureReason.missingCookie:
        return "未配置抖音 Cookie，请前往账号管理配置完整登录 Cookie";
      case DouyinSearchAuthFailureReason.onlyTtwid:
        return "当前仅配置了 ttwid，房间或主播搜索需要完整登录 Cookie";
      case DouyinSearchAuthFailureReason.incompleteCookie:
        return "当前抖音 Cookie 未检测到完整登录态，请重新获取完整 Cookie";
      case DouyinSearchAuthFailureReason.expired:
        return "抖音 Cookie 已过期，请重新获取";
      case DouyinSearchAuthFailureReason.rejected:
        return "已配置 Cookie，但抖音仍拒绝搜索；可能是 Cookie 失效或触发风控，请稍后重试或重新获取 Cookie";
      case DouyinSearchAuthFailureReason.challenge:
        return "抖音返回了验证页面或风控挑战，请重新网页登录后再试";
    }
  }
}

class DouyinSite implements LiveSite, LiveRoomCategoryResolver {
  static const _roomDataRetryDelay = Duration(milliseconds: 300);
  static const _emptyRoomDataMessage = "抖音暂未返回直播间数据，请稍后重试，或通过主播固定直播间链接重新进入";

  DouyinSite({DouyinAbogusSigner? abogusSigner})
      : _abogusSigner = abogusSigner ?? DouyinSign.getAbogusUrl;

  final DouyinAbogusSigner _abogusSigner;
  Future<Map<String, String>>? _partitionImagesFuture;
  List<dynamic>? _roomCategoryData;
  DateTime? _roomCategorySavedAt;
  Future<List<dynamic>>? _roomCategoryRequest;

  /// Resolves the aspect ratio advertised by a Douyin live stream.
  ///
  /// Douyin has returned the dimensions in two different places over time:
  /// older room responses put them in `stream_url.extra`, while newer
  /// responses put a `resolution` string in the JSON encoded
  /// `live_core_sdk_data.pull_data.stream_data` payload.  The stream remains
  /// a single, already-composited video in both cases, so callers only need
  /// the ratio.  A missing or malformed hint returns `null` and lets the
  /// player use its normal fallback.
  static double? resolveStreamAspectRatio(dynamic streamUrl) {
    final stream = _asMap(streamUrl);
    if (stream == null) return null;

    // `extra` is the authoritative value in the legacy room response.  It
    // can itself be a map, a JSON string, or (in a few responses) a compact
    // resolution string.
    final fromExtra = _aspectRatioFromValue(stream["extra"]);
    if (fromExtra != null) return fromExtra;

    final liveCore = _asMap(stream["live_core_sdk_data"]);
    final pullData = _asMap(liveCore?["pull_data"]);
    final streamData = _decodeJsonMap(pullData?["stream_data"]);
    if (streamData == null) {
      return _aspectRatioFromOrientation(stream["stream_orientation"]);
    }

    // sdk_params has appeared under both the stream_data root and its
    // `common` object. Search only this decoded payload so unrelated room
    // metadata cannot accidentally win.
    final sdkParams = _findMapValue(streamData, "sdk_params");
    return _aspectRatioFromValue(sdkParams) ??
        _aspectRatioFromOrientation(stream["stream_orientation"]);
  }

  static double? _aspectRatioFromOrientation(dynamic value) {
    final text = value?.toString().trim().toLowerCase() ?? "";
    if (text.contains("portrait") ||
        text.contains("vertical") ||
        text.contains("竖")) {
      return 9 / 16;
    }
    if (text.contains("landscape") ||
        text.contains("horizontal") ||
        text.contains("横")) {
      return 16 / 9;
    }
    return null;
  }

  static Map<dynamic, dynamic>? _asMap(dynamic value) {
    return value is Map ? value : null;
  }

  static dynamic _decodeJson(dynamic value) {
    if (value is! String) return value;
    final text = value.trim();
    if (text.isEmpty) return null;
    try {
      return json.decode(text);
    } catch (_) {
      return null;
    }
  }

  static Map<dynamic, dynamic>? _decodeJsonMap(dynamic value) {
    final decoded = _decodeJson(value);
    final map = _asMap(decoded);
    if (map != null) return map;
    // Some responses double-encode stream_data or sdk_params.
    final nested = _decodeJson(decoded);
    return _asMap(nested);
  }

  static dynamic _findMapValue(dynamic value, String key) {
    final map = _asMap(value);
    if (map != null) {
      if (map.containsKey(key)) return map[key];
      for (final child in map.values) {
        final found = _findMapValue(child, key);
        if (found != null) return found;
      }
    }
    if (value is Iterable) {
      for (final child in value) {
        final found = _findMapValue(child, key);
        if (found != null) return found;
      }
    }
    return null;
  }

  static double? _aspectRatioFromValue(dynamic value) {
    if (value == null) return null;
    final decoded = _decodeJson(value);
    if (!identical(decoded, value)) {
      final parsed = _aspectRatioFromValue(decoded);
      if (parsed != null) return parsed;
    }

    final map = _asMap(value);
    if (map != null) {
      final width = _positiveNumber(map["width"]);
      final height = _positiveNumber(map["height"]);
      if (width != null && height != null) {
        return _validAspectRatio(width / height);
      }
      for (final key in const ["resolution", "video_resolution", "size"]) {
        final parsed = _aspectRatioFromValue(map[key]);
        if (parsed != null) return parsed;
      }
      return null;
    }

    if (value is! String) return null;
    final text = value.trim();
    if (text.isEmpty) return null;
    // Accept the formats seen in room payloads: 1080x1920, 1080*1920,
    // 1080×1920 and the conventional 9:16 notation.
    final match = RegExp(r"^(\d+(?:\.\d+)?)\s*[xX×*:：]\s*(\d+(?:\.\d+)?)$")
        .firstMatch(text);
    if (match == null) return null;
    final width = double.tryParse(match.group(1)!);
    final height = double.tryParse(match.group(2)!);
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }
    return _validAspectRatio(width / height);
  }

  static double? _positiveNumber(dynamic value) {
    if (value is num) {
      return value > 0 ? value.toDouble() : null;
    }
    if (value is String) {
      final parsed = double.tryParse(value.trim());
      return parsed != null && parsed > 0 ? parsed : null;
    }
    return null;
  }

  static double? _validAspectRatio(double ratio) {
    if (!ratio.isFinite || ratio <= 0 || ratio > 20) return null;
    return ratio;
  }

  @override
  Future<LiveStatusState> getLiveStatusState({required String roomId}) async {
    if (roomId.trim().isEmpty) return LiveStatusState.unknown;
    try {
      final status = await _tryGetLiveStatus(roomId.trim());
      if (status != null) {
        return status ? LiveStatusState.live : LiveStatusState.offline;
      }
      return (await getRoomDetail(roomId: roomId)).resolvedLiveStatus;
    } on CoreCancelledError {
      rethrow;
    } catch (_) {
      return LiveStatusState.unknown;
    }
  }

  @override
  String id = "douyin";

  @override
  String name = "抖音直播";

  @override
  LiveDanmaku getDanmaku() => DouyinDanmaku();

  /// 使用 QQBrowser User-Agent（参考 DouyinLiveRecorder）
  static const String kDefaultUserAgent =
      "Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/116.0.5845.97 Safari/537.36 Core/1.116.567.400 QQBrowser/19.7.6764.400";

  /// Keep the search fingerprint internally consistent. Search used to sign
  /// with QQBrowser/Chrome 116 while declaring Edge 125 in both the query and
  /// client-hint headers, which is a strong anti-bot signal.
  static const String kSearchUserAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36 Edg/125.0.0.0";

  static const String kDefaultReferer = "https://live.douyin.com";

  static const String kDefaultAuthority = "live.douyin.com";
  static const Duration _webCookieCacheTtl = Duration(minutes: 5);
  static final Map<String, String> _webCookieCache = <String, String>{};
  static final Map<String, DateTime> _webCookieCacheAt = <String, DateTime>{};
  late final String _fallbackSearchWebId = _generateSearchWebId();

  /// 默认 Cookie - 只需要 ttwid 字段即可获取所有画质（包括蓝光）
  /// 经过测试验证，LOGIN_STATUS=1 等其他字段都是可选的
  static const String kDefaultCookie =
      "ttwid=1%7CB1qls3GdnZhUov9o2NxOMxxYS2ff6OSvEWbv0ytbES4%7C1680522049%7C280d802d6d478e3e78d0c807f7c487e7ffec0ae4e5fdd6a0fe74c3c6af149511";

  /// 用户设置的 cookie
  String cookie = "";

  void _logDebug(String msg) {
    // 同时使用 print 和 CoreLog 确保日志输出
    print("[Douyin] $msg");
    CoreLog.d("[Douyin] $msg");
  }

  void _logElapsed(String label, Stopwatch stopwatch) {
    stopwatch.stop();
    _logDebug("$label 耗时 ${stopwatch.elapsedMilliseconds}ms");
  }

  void _throwIfCancelled(CoreCancellation? cancellation) {
    if (cancellation?.isCancelled ?? false) {
      throw CoreCancelledError();
    }
  }

  Map<String, dynamic> headers = {
    "Authority": kDefaultAuthority,
    "Referer": kDefaultReferer,
    "User-Agent": kDefaultUserAgent,
  };

  Future<Map<String, dynamic>> getRequestHeaders() async {
    try {
      // 如果用户已设置 cookie，直接使用用户的 cookie
      if (cookie.isNotEmpty) {
        headers["cookie"] = DouyinCookieHelper.normalizeInput(cookie);
        return headers;
      }

      // 使用默认的 ttwid cookie（只需要 ttwid 即可获取所有画质）
      headers["cookie"] = kDefaultCookie;
      return headers;
    } catch (e) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      CoreLog.error(e);
      if (!(headers["cookie"]?.toString().isNotEmpty ?? false)) {
        headers["cookie"] = kDefaultCookie;
      }
      return headers;
    }
  }

  Future<String> _getDanmakuCookie(
    String webRid, {
    CoreCancellation? cancellation,
  }) async {
    _throwIfCancelled(cancellation);
    final stopwatch = Stopwatch()..start();
    final requestHeaders = await getRequestHeaders();
    _throwIfCancelled(cancellation);
    final baseCookie = requestHeaders["cookie"]?.toString() ?? "";
    try {
      final webCookie = await _getWebCookie(
        webRid,
        cancellation: cancellation,
      ).timeout(const Duration(seconds: 5));
      _throwIfCancelled(cancellation);
      final merged = _mergeCookieValues(
        baseCookie,
        webCookie,
        preferBase: cookie.isNotEmpty,
      );
      _logElapsed("_getDanmakuCookie($webRid)", stopwatch);
      return merged;
    } catch (e) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      CoreLog.error(e);
      _logElapsed("_getDanmakuCookie($webRid) fallback", stopwatch);
      return baseCookie;
    }
  }

  String _mergeCookieValues(
    String baseCookie,
    String extraCookie, {
    bool preferBase = false,
  }) {
    final base = _parseCookieValue(baseCookie);
    final extra = _parseCookieValue(extraCookie);
    final merged = preferBase ? {...extra, ...base} : {...base, ...extra};
    return merged.entries
        .map((entry) => "${entry.key}=${entry.value}")
        .join("; ");
  }

  Map<String, String> _parseCookieValue(String cookieValue) {
    final cookieMap = <String, String>{};
    for (final part in cookieValue.split(";")) {
      final item = part.trim();
      if (item.isEmpty) {
        continue;
      }
      final separatorIndex = item.indexOf("=");
      if (separatorIndex <= 0) {
        continue;
      }
      final rawKey = item.substring(0, separatorIndex).trim();
      final lowerKey = rawKey.toLowerCase();
      final key =
          lowerKey == "ttwid" || lowerKey == "__ac_nonce" ? lowerKey : rawKey;
      final value = item.substring(separatorIndex + 1).trim();
      if (key.isNotEmpty) {
        cookieMap[key] = value;
      }
    }
    return cookieMap;
  }

  @override
  Future<List<LiveCategory>> getCategores() async {
    final categoryData = await _loadRoomCategoryData();
    final externalImages = await _loadExternalPartitionImages();
    return _parseCategories(categoryData, externalImages);
  }

  List<LiveCategory> _parseCategories(
    List<dynamic> categoryData,
    Map<String, String> externalImages,
  ) {
    final categories = <LiveCategory>[];

    for (final rawItem in categoryData) {
      if (rawItem is! Map) {
        continue;
      }
      final partition = rawItem["partition"];
      if (partition is! Map) {
        continue;
      }
      final idStr = partition["id_str"] ?? partition["id"];
      final type = partition["type"];
      final name = _partitionTitle(partition);
      if (idStr == null || type == null || name == null) {
        continue;
      }
      List<LiveSubCategory> subs = [];
      final id = '$idStr,$type';
      if (!_isPartitionKey(id)) continue;
      final pic = _pickPartitionImageUrl(partition) ??
          _partitionImageFallback('$idStr', name, externalImages);

      // 递归解析所有子分类（抖音游戏分区存在三级）。
      final subPartitions = rawItem["sub_partition"];
      if (subPartitions is List) {
        for (final subItem in subPartitions) {
          final subCategory = _parseSubCategory(
            subItem,
            id,
            externalImages: externalImages,
          );
          if (subCategory != null) {
            subs.add(subCategory);
          }
        }
      }

      var category = LiveCategory(
        children: subs,
        id: id,
        name: name,
        pic: pic,
      );
      subs.insert(
        0,
        LiveSubCategory(
          id: category.id,
          name: category.name,
          parentId: category.id,
          pic: category.pic,
        ),
      );
      categories.add(category);
    }
    return categories;
  }

  Future<List<dynamic>> _loadRoomCategoryData() async {
    final cached = _roomCategoryData;
    final savedAt = _roomCategorySavedAt;
    if (cached != null &&
        savedAt != null &&
        DateTime.now().difference(savedAt) < const Duration(hours: 12)) {
      return cached;
    }
    final pending = _roomCategoryRequest;
    if (pending != null) return pending;
    final request = _fetchRoomCategoryData();
    _roomCategoryRequest = request;
    try {
      return await request;
    } finally {
      if (identical(_roomCategoryRequest, request)) _roomCategoryRequest = null;
    }
  }

  Future<List<dynamic>> _fetchRoomCategoryData() async {
    try {
      final html = await HttpClient.instance.getText(
        'https://live.douyin.com/',
        queryParameters: {},
        header: await getRequestHeaders(),
      );
      final data = _extractCategoryRenderData(html)['categoryData'];
      if (data is! List || _parseCategories(data, const {}).isEmpty) {
        throw CoreError('抖音分区目录暂不可用', kind: CoreErrorKind.response);
      }
      _roomCategoryData = data;
      _roomCategorySavedAt = DateTime.now();
      return data;
    } on CoreError {
      rethrow;
    } catch (error) {
      throw CoreError('读取抖音分区目录失败', kind: CoreErrorKind.response, cause: error);
    }
  }

  static bool _isPartitionKey(String value) =>
      RegExp(r'^[1-9]\d*,[1-9]\d*$').hasMatch(value);

  @override
  Future<LiveSubCategory?> resolveRoomCategory(LiveRoomDetail detail) async {
    final childId = detail.categoryId?.trim() ?? '';
    final id =
        childId.isNotEmpty ? childId : detail.categoryParentId?.trim() ?? '';
    if (id.isEmpty) return null;
    final name =
        (childId.isNotEmpty ? detail.categoryName : detail.categoryParentName)
            ?.trim();
    if (_isPartitionKey(id) && name != null && name.isNotEmpty) {
      final parentId = detail.categoryParentId?.trim() ?? '';
      return LiveSubCategory(
        id: id,
        name: name,
        parentId: _isPartitionKey(parentId) ? parentId : id,
        pic: detail.categoryPic,
      );
    }
    // A malformed composite key must never become an unrelated raw-ID match.
    if (id.contains(',') && !_isPartitionKey(id)) return null;
    final categories =
        _parseCategories(await _loadRoomCategoryData(), const {});
    final matches = <String, LiveSubCategory>{};
    void visit(LiveSubCategory node) {
      if (_isPartitionKey(node.id) &&
          (node.id == id ||
              (!id.contains(',') && node.id.split(',')[0] == id))) {
        matches['${node.id}:${node.parentId}'] = node;
      }
      for (final child in node.children) {
        visit(child);
      }
    }

    for (final root in categories) {
      for (final child in root.children) {
        visit(child);
      }
    }
    if (matches.length == 1) return matches.values.single;
    // The room may disambiguate repeated IDs by its explicit parent tag.
    final parent = detail.categoryParentId?.trim() ?? '';
    if (parent.isNotEmpty) {
      final filtered = matches.values.where((node) =>
          node.parentId == parent ||
          (!parent.contains(',') && node.parentId.split(',')[0] == parent));
      if (filtered.length == 1) return filtered.single;
    }
    return null;
  }

  /// 递归解析分区；任意层级数据异常时返回 null，由调用方跳过该节点。
  LiveSubCategory? _parseSubCategory(
    dynamic item,
    String parentId, {
    required Map<String, String> externalImages,
  }) {
    if (item is! Map) {
      return null;
    }
    final partition = item["partition"];
    if (partition is! Map) {
      return null;
    }
    final idStr = partition["id_str"] ?? partition["id"];
    final type = partition["type"];
    final id = '$idStr,$type';
    final name = _partitionTitle(partition);
    if (idStr == null || type == null || name == null || !_isPartitionKey(id)) {
      return null;
    }

    final children = <LiveSubCategory>[];
    final subPartitions = item["sub_partition"];
    if (subPartitions is List) {
      for (final subItem in subPartitions) {
        final child = _parseSubCategory(
          subItem,
          id,
          externalImages: externalImages,
        );
        if (child != null) {
          children.add(child);
        }
      }
    }

    return LiveSubCategory(
      id: id,
      name: name,
      parentId: parentId,
      pic: _pickPartitionImageUrl(partition) ??
          _partitionImageFallback('$idStr', name, externalImages),
      children: children,
    );
  }

  Future<Map<String, String>> _loadExternalPartitionImages() {
    final cached = _partitionImagesFuture;
    if (cached != null) {
      return cached;
    }
    final future = Future.wait<Map<String, String>>([
      _queryExternalPartitionImages(_queryBilibiliPartitionImages),
      _queryExternalPartitionImages(_queryDouyuPartitionImages),
      _queryExternalPartitionImages(_queryHuyaPartitionImages),
    ]).then((sources) {
      final images = <String, String>{};
      // Keep the first result when platforms share a title. The order gives
      // the existing Bilibili mapping priority, while other platforms fill
      // in titles that Bilibili does not expose.
      for (final source in sources) {
        for (final entry in source.entries) {
          images.putIfAbsent(entry.key, () => entry.value);
        }
      }
      for (final entry in _douyinPartitionImagesByName.entries) {
        images.putIfAbsent(entry.key.trim().toLowerCase(), () => entry.value);
      }
      return images;
    });
    _partitionImagesFuture = future;
    return future;
  }

  Future<Map<String, String>> _queryExternalPartitionImages(
    Future<Map<String, String>> Function() query,
  ) async {
    try {
      return await query().timeout(const Duration(seconds: 2));
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, String>> _queryBilibiliPartitionImages() async {
    try {
      final categories = await BiliBiliSite().getCategores();
      return _partitionImagesFromCategories(categories);
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, String>> _queryDouyuPartitionImages() async {
    try {
      final categories = await DouyuSite().getCategores();
      return _partitionImagesFromCategories(categories);
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, String>> _queryHuyaPartitionImages() async {
    try {
      final categories = await HuyaSite().getCategores();
      return _partitionImagesFromCategories(categories);
    } catch (_) {
      return const {};
    }
  }

  Map<String, String> _partitionImagesFromCategories(
    List<LiveCategory> categories,
  ) {
    final images = <String, String>{};
    for (final category in categories) {
      for (final child in category.children) {
        final name = child.name.trim();
        final pic = child.pic?.trim() ?? '';
        if (name.isNotEmpty && isHttpImageUrl(pic)) {
          images.putIfAbsent(name.toLowerCase(), () => pic);
        }
      }
    }
    return images;
  }

  /// 分区标题，抖音不同接口用 title / name 两种字段。
  String? _partitionTitle(dynamic partition) {
    if (partition is! Map) {
      return null;
    }
    final title = (partition["title"] ?? partition["name"])?.toString().trim();
    return (title == null || title.isEmpty) ? null : title;
  }

  /// 抖音分区无官方图片，用 [douyinPartitionImages] 静态映射兜底
  /// （借 B站分区封面，key 为分区 id_str）。
  String? _partitionImageFallback(
    String partitionIdStr,
    String? title,
    Map<String, String> externalImages,
  ) {
    final byId = douyinPartitionImages[partitionIdStr];
    if (byId != null || title == null) {
      return byId;
    }
    final name = title.trim().toLowerCase();
    final exact = externalImages[name] ?? _douyinPartitionImagesByName[name];
    if (exact != null) {
      return exact;
    }
    for (final aliases in _douyinPartitionImageNameAliases) {
      if (aliases.any((alias) => alias.toLowerCase() == name)) {
        for (final alias in aliases) {
          final image = externalImages[alias.toLowerCase()] ??
              _douyinPartitionImagesByName[alias];
          if (image != null) {
            return image;
          }
        }
      }
    }
    return null;
  }

  String? _pickPartitionImageUrl(dynamic data) {
    if (data == null) {
      return null;
    }
    if (data is String) {
      final value = data.trim();
      // 只接受 http(s) 图片地址；分区数据里常有无意义字符串
      // （如 id_str 的 "101"），不能当作图片 URL 返回。
      return isHttpImageUrl(value) ? value : null;
    }
    if (data is List) {
      for (final item in data) {
        final value = _pickPartitionImageUrl(item);
        if (value != null && value.isNotEmpty) {
          return value;
        }
      }
      return null;
    }
    if (data is! Map) {
      return null;
    }

    for (final key in const [
      "icon",
      "icons",
      "cover",
      "background",
      "avatar_thumb",
      "image",
      "image_url",
      "url",
      "url_list",
      "static_icon",
    ]) {
      final value = _pickPartitionImageUrl(data[key]);
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }

    for (final value in data.values) {
      final resolved = _pickPartitionImageUrl(value);
      if (resolved != null && resolved.isNotEmpty) {
        return resolved;
      }
    }
    return null;
  }

  String? _resolveCategoryValue(
    dynamic source,
    List<String> keys, {
    int depth = 0,
  }) {
    if (depth > 6) {
      return null;
    }
    if (source is List) {
      for (final item in source) {
        final value = _resolveCategoryValue(item, keys, depth: depth + 1);
        if (value != null && value.isNotEmpty) {
          return value;
        }
      }
      return null;
    }
    if (source is! Map) {
      return null;
    }
    for (final key in keys) {
      final value = source[key]?.toString().trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    for (final value in source.values) {
      final resolved = _resolveCategoryValue(value, keys, depth: depth + 1);
      if (resolved != null && resolved.isNotEmpty) {
        return resolved;
      }
    }
    return null;
  }

  Map<String, String?> _resolveDouyinCategoryInfo(dynamic roomData) {
    final room = roomData is Map ? roomData : <String, dynamic>{};
    final partitionRoadMap =
        room["partition_road_map"] ?? room["partitionRoadMap"];
    final partition = room["partition"] ??
        room["room_partition"] ??
        room["partitionInfo"] ??
        (partitionRoadMap is List && partitionRoadMap.isNotEmpty
            ? partitionRoadMap.last
            : null);
    final parentPartition = room["parent_partition"] ??
        room["partition_parent"] ??
        (partition is Map
            ? partition["parent_partition"] ??
                partition["partition_parent"] ??
                partition["parent"]
            : null) ??
        (partitionRoadMap is List && partitionRoadMap.length > 1
            ? partitionRoadMap.first
            : null) ??
        room["partitionInfo"];

    final partitionId = _roomPartitionKey(partition);
    final gameData = room['game_data'];
    final gameTag = gameData is Map ? gameData['game_tag_info'] : null;
    final gameId = gameTag is Map && gameTag['is_game']?.toString() == '1'
        ? gameTag['game_tag_id']?.toString().trim()
        : null;
    final hasGameTag = gameId != null && (int.tryParse(gameId) ?? 0) > 0;
    return {
      "categoryId": partitionId ?? (hasGameTag ? gameId : null),
      "categoryName": _resolveCategoryValue(partition, const [
            "title",
            "name",
            "partition_title",
          ]) ??
          (partitionId == null && hasGameTag
              ? (gameTag as Map)['game_tag_name']?.toString().trim()
              : null),
      "categoryParentId": _roomPartitionKey(parentPartition),
      "categoryParentName": _resolveCategoryValue(parentPartition, const [
        "title",
        "name",
        "partition_title",
      ]),
      "categoryPic": _pickPartitionImageUrl(partition) ??
          _pickPartitionImageUrl(parentPartition),
    };
  }

  String? _roomPartitionKey(dynamic partition) {
    if (partition is! Map) return null;
    // ID and type must belong to the same node, never to separate descendants.
    final rawId = partition['id_str'] ??
        partition['id'] ??
        partition['partition_id'] ??
        partition['partition'];
    final id = rawId is String || rawId is num ? rawId.toString().trim() : null;
    if (id != null && id.isNotEmpty) {
      final type =
          (partition['type'] ?? partition['partition_type'])?.toString().trim();
      return type == null || type.isEmpty ? id : '$id,$type';
    }
    for (final key in ['partition', 'partition_info', 'partitionInfo']) {
      final nested = _roomPartitionKey(partition[key]);
      if (nested != null) return nested;
    }
    return null;
  }

  Map<String, dynamic> _extractCategoryRenderData(String html) {
    const marker = r'\"categoryData\":';
    final markerIndex = html.indexOf(marker);
    if (markerIndex < 0) {
      throw CoreError("抖音分类数据解析失败");
    }
    final arrayStart = html.indexOf("[", markerIndex);
    if (arrayStart < 0) {
      throw CoreError("鎶栭煶鍒嗙被鏁版嵁瑙ｆ瀽澶辫触");
    }
    final escapedArray = _extractEscapedJsonArray(html, arrayStart);
    final normalizedJson = '{"categoryData":$escapedArray}'
        .replaceAll(r'\"', '"')
        .replaceAll(r"\/", "/")
        .replaceAll(r"\\", "\\");
    return json.decode(normalizedJson) as Map<String, dynamic>;
  }

  String _extractEscapedJsonArray(String source, int startIndex) {
    final buffer = StringBuffer();
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = startIndex; i < source.length; i++) {
      final char = source[i];
      buffer.write(char);

      if (escaped) {
        escaped = false;
        continue;
      }
      if (char == "\\") {
        escaped = true;
        continue;
      }
      if (char == '"') {
        inString = !inString;
        continue;
      }
      if (inString) {
        continue;
      }
      if (char == "[") {
        depth += 1;
      } else if (char == "]") {
        depth -= 1;
        if (depth == 0) {
          return buffer.toString();
        }
      }
    }
    throw CoreError("抖音分类数据解析失败");
  }

  List _resolveCategoryRoomData(dynamic result) {
    if (result is Map && result["status_code"] == 444) {
      throw CoreError("", statusCode: 444);
    }
    if (result is! Map) {
      throw CoreError("抖音分类接口返回异常");
    }
    final data = result["data"];
    if (data is! Map) {
      throw CoreError("抖音分类接口返回异常，可能已触发访问限制");
    }
    final rooms = data["data"];
    if (rooms is! List) {
      throw CoreError("抖音分类接口返回异常，可能已触发访问限制");
    }
    return rooms;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(
    LiveSubCategory category, {
    int page = 1,
  }) async {
    if (!_isPartitionKey(category.id)) {
      throw CoreError('抖音分区参数无效，缺少有效的分区 ID 或类型', kind: CoreErrorKind.response);
    }
    var ids = category.id.split(',');
    var partitionId = ids[0];
    var partitionType = ids[1];

    String serverUrl =
        "https://live.douyin.com/webcast/web/partition/detail/room/v2/";
    var uri = Uri.parse(serverUrl).replace(
      scheme: "https",
      port: 443,
      queryParameters: {
        "aid": '6383',
        "app_name": "douyin_web",
        "live_id": '1',
        "device_platform": "web",
        "language": "zh-CN",
        "enter_from": "link_share",
        "cookie_enabled": "true",
        "screen_width": "1980",
        "screen_height": "1080",
        "browser_language": "zh-CN",
        "browser_platform": "Win32",
        "browser_name": "Edge",
        "browser_version": "125.0.0.0",
        "browser_online": "true",
        "count": '15',
        "offset": ((page - 1) * 15).toString(),
        "partition": partitionId,
        "partition_type": partitionType,
        "req_from": '2',
      },
    );
    var requestUrl = _abogusSigner(uri.toString(), kDefaultUserAgent);

    var result = await HttpClient.instance.getJson(
      requestUrl,
      header: await getRequestHeaders(),
    );

    final roomData = _resolveCategoryRoomData(result);
    var hasMore = roomData.length >= 15;
    var items = <LiveRoomItem>[];
    for (var item in roomData) {
      var roomItem = LiveRoomItem(
        roomId: item["web_rid"],
        title: item["room"]["title"].toString(),
        cover: item["room"]["cover"]["url_list"][0].toString(),
        userName: item["room"]["owner"]["nickname"].toString(),
        online: int.tryParse(
              item["room"]["room_view_stats"]["display_value"].toString(),
            ) ??
            0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    String serverUrl =
        "https://live.douyin.com/webcast/web/partition/detail/room/v2/";
    var uri = Uri.parse(serverUrl).replace(
      scheme: "https",
      port: 443,
      queryParameters: {
        "aid": '6383',
        "app_name": "douyin_web",
        "live_id": '1',
        "device_platform": "web",
        "language": "zh-CN",
        "enter_from": "link_share",
        "cookie_enabled": "true",
        "screen_width": "1980",
        "screen_height": "1080",
        "browser_language": "zh-CN",
        "browser_platform": "Win32",
        "browser_name": "Edge",
        "browser_version": "125.0.0.0",
        "browser_online": "true",
        "count": '15',
        "offset": ((page - 1) * 15).toString(),
        "partition": '720',
        "partition_type": '1',
        "req_from": '2',
      },
    );
    var requestUrl = DouyinSign.getAbogusUrl(uri.toString(), kDefaultUserAgent);

    var result = await HttpClient.instance.getJson(
      requestUrl,
      header: await getRequestHeaders(),
    );

    final roomData = _resolveCategoryRoomData(result);
    var hasMore = roomData.length >= 15;
    var items = <LiveRoomItem>[];
    for (var item in roomData) {
      var roomItem = LiveRoomItem(
        roomId: item["web_rid"],
        title: item["room"]["title"].toString(),
        cover: item["room"]["cover"]["url_list"][0].toString(),
        userName: item["room"]["owner"]["nickname"].toString(),
        online: int.tryParse(
              item["room"]["room_view_stats"]["display_value"].toString(),
            ) ??
            0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({
    required String roomId,
    String? secUserId,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      // 有两种roomId，一种是webRid，一种是roomId
      // roomId是一次性的，用户每次重新开播都会生成一个新的roomId
      // roomId一般长度为19位，例如：7376429659866598196
      // webRid是固定的，用户每次开播都是同一个webRid
      // webRid一般长度为11-12位，例如：416144012050
      // 这里简单进行判断，如果roomId长度小于15，则认为是webRid
      if (roomId.endsWith('.')) {
        try {
          return await getRoomDetailByWebRid(roomId);
        } catch (error) {
          if (error is CoreCancelledError ||
              (error is CoreError && error.statusCode == 444)) {
            rethrow;
          }
          final webRidWithoutDot = roomId.substring(0, roomId.length - 1);
          _logDebug(
            "抖音房间号 $roomId 解析失败，移除末尾句点后重试：$webRidWithoutDot",
          );
          return await getRoomDetailByWebRid(webRidWithoutDot);
        }
      }
      if (roomId.length <= 16) {
        return await getRoomDetailByWebRid(roomId);
      }

      return await getRoomDetailByRoomId(roomId, secUserId: secUserId);
    } finally {
      _logElapsed("getRoomDetail($roomId)", stopwatch);
    }
  }

  /// 通过roomId获取直播间信息
  /// - [roomId] 直播间ID
  /// - 返回直播间信息
  Future<LiveRoomDetail> getRoomDetailByRoomId(
    String roomId, {
    String? secUserId,
  }) async {
    final stopwatch = Stopwatch()..start();
    var roomData = await _getRoomDataByRoomId(
      roomId,
      secUserId: secUserId,
    );
    var room = _roomFromRoomData(roomData);
    if (room == null || room.isEmpty) {
      await Future<void>.delayed(_roomDataRetryDelay);
      roomData = await _getRoomDataByRoomId(
        roomId,
        secUserId: secUserId,
      );
      room = _roomFromRoomData(roomData);
      if (room == null || room.isEmpty) {
        // The reflow API occasionally returns an empty `data` object
        // while the corresponding share page still contains the room snapshot.
        // Use that page as a last resort before reporting an invalid room.
        try {
          final pageData = await _getRoomDataByReflowHtml(roomId);
          room = _roomFromRoomData(pageData);
        } catch (error) {
          if (error is CoreCancelledError) {
            rethrow;
          }
          CoreLog.error(error);
        }
        if (room == null || room.isEmpty) {
          throw CoreError(
            _emptyRoomDataMessage,
            kind: CoreErrorKind.response,
          );
        }
      }
    }

    final owner = room["owner"];
    final webRid = owner is Map ? _detailText(owner["web_rid"]) : "";
    if (!RegExp(r'^\d{1,16}$').hasMatch(webRid) || int.tryParse(webRid) == 0) {
      throw CoreError("抖音直播间已失效，无法取得主播固定房间号，请通过搜索或主播主页重新进入");
    }
    if (_parseDouyinStatus(room["status"]) != 2) {
      final result = await getRoomDetailByWebRid(webRid);
      _logElapsed("getRoomDetailByRoomId($roomId) redirect", stopwatch);
      return result;
    }
    final detail = await _buildRoomDetail(
      webRid: webRid,
      room: room,
      anchor: owner is Map ? owner : const {},
      status: true,
      realRoomId: roomId,
    );
    _logElapsed("getRoomDetailByRoomId($roomId)", stopwatch);
    return detail;
  }

  /// 通过WebRid获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> getRoomDetailByWebRid(String webRid) async {
    final stopwatch = Stopwatch()..start();
    try {
      var result = await _getRoomDetailByWebRidApi(webRid);
      _logElapsed("getRoomDetailByWebRid($webRid) api", stopwatch);
      return result;
    } catch (e) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      CoreLog.error(e);
      if (e is CoreError && e.statusCode == 444) {
        rethrow;
      }
    }
    final result = await _getRoomDetailByWebRidHtml(webRid);
    _logElapsed("getRoomDetailByWebRid($webRid) html", stopwatch);
    return result;
  }

  /// 通过WebRid访问直播间API，从API中获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> _getRoomDetailByWebRidApi(String webRid) async {
    final stopwatch = Stopwatch()..start();
    final data = await _getRoomDataByApi(webRid);
    final rooms = data["data"];
    final room = rooms is List && rooms.isNotEmpty && rooms.first is Map
        ? rooms.first as Map
        : const {};
    final anchor = _detailAnchor(data["user"], room["owner"]);
    final status = _detailLiveStatus(room, data, anchor);
    final detail = await _buildRoomDetail(
      webRid: webRid,
      room: room,
      anchor: status ? _detailAnchor(room["owner"], anchor) : anchor,
      status: status,
    );
    _logElapsed("_getRoomDetailByWebRidApi($webRid)", stopwatch);
    return detail;
  }

  /// 通过WebRid访问直播间网页，从网页HTML中获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> _getRoomDetailByWebRidHtml(String webRid) async {
    final stopwatch = Stopwatch()..start();
    final roomData = await _getRoomDataByHtml(webRid);
    final store = roomData["roomStore"];
    final info = store is Map ? store["roomInfo"] : null;
    if (info is! Map) {
      throw CoreError("抖音直播间页面缺少房间信息", kind: CoreErrorKind.response);
    }
    final room = info["room"] is Map ? info["room"] as Map : const {};
    final anchor = _detailAnchor(info["anchor"], room["owner"]);
    final status = _detailLiveStatus(room, info, anchor);
    final detail = await _buildRoomDetail(
      webRid: webRid,
      room: room,
      anchor: status ? _detailAnchor(room["owner"], anchor) : anchor,
      status: status,
      userUniqueId: status ? resolveUserUniqueIdFromRoomData(roomData) : null,
    );
    _logElapsed("_getRoomDetailByWebRidHtml($webRid)", stopwatch);
    return detail;
  }

  String _detailText(dynamic value) => value?.toString().trim() ?? "";

  Map _detailAnchor(dynamic primary, dynamic fallback) {
    if (primary is Map && _detailText(primary["nickname"]).isNotEmpty) {
      return primary;
    }
    return fallback is Map ? fallback : const {};
  }

  bool _detailLiveStatus(Map room, Map info, Map anchor) {
    // Room status and user.live_status are different upstream enums.
    final rawRoomStatus =
        room["status"] ?? room["room_status"] ?? info["room_status"];
    final roomStatus = _parseDouyinStatus(rawRoomStatus);
    if (roomStatus == 2) return true;
    if (roomStatus == 4) return false;
    // An absent room alone is not evidence of an offline anchor.
    if (rawRoomStatus == null &&
        _parseDouyinStatus(anchor["live_status"]) == 0) {
      return false;
    }
    throw CoreError("抖音直播间状态不明确，请稍后再试", kind: CoreErrorKind.response);
  }

  Future<LiveRoomDetail> _buildRoomDetail({
    required String webRid,
    required Map room,
    required Map anchor,
    required bool status,
    String? realRoomId,
    String? userUniqueId,
  }) async {
    final name = _detailText(anchor["nickname"]);
    final anchorId =
        _detailText(anchor["id_str"] ?? anchor["id"] ?? anchor["sec_uid"]);
    final anchorWebRid = _detailText(anchor["web_rid"]);
    if (name.isEmpty ||
        (!status &&
            (anchorId.isEmpty || anchorId == "0") &&
            (anchorWebRid.isEmpty || anchorWebRid != webRid))) {
      throw CoreError("抖音直播间缺少有效主播信息", kind: CoreErrorKind.response);
    }
    final roomId = realRoomId ?? _detailText(room["id_str"] ?? room["id"]);
    if (status && (roomId.isEmpty || roomId == "0")) {
      throw CoreError("抖音直播间缺少房间ID", kind: CoreErrorKind.response);
    }
    final categoryInfo = _resolveDouyinCategoryInfo(room);
    final stats = room["room_view_stats"];
    return LiveRoomDetail(
      roomId: webRid,
      title: _detailText(room["title"]),
      cover: status ? _firstImageUrl(room["cover"]) : "",
      userName: name,
      userAvatar: _firstImageUrl(anchor["avatar_thumb"]),
      online: status && stats is Map
          ? int.tryParse(_detailText(stats["display_value"])) ?? 0
          : 0,
      status: status,
      url: "https://live.douyin.com/$webRid",
      introduction: _detailText(anchor["signature"]),
      notice: "",
      categoryId: categoryInfo["categoryId"],
      categoryName: categoryInfo["categoryName"],
      categoryParentId: categoryInfo["categoryParentId"],
      categoryParentName: categoryInfo["categoryParentName"],
      categoryPic: categoryInfo["categoryPic"],
      danmakuData: DouyinDanmakuArgs(
        webRid: webRid,
        roomId: roomId,
        userId:
            status ? userUniqueId ?? generateRandomNumber(12).toString() : "",
        cookie: status ? await _getDanmakuCookie(webRid) : "",
      ),
      data: status ? room["stream_url"] : <String, dynamic>{},
    );
  }

  String resolveUserUniqueIdFromRoomData(dynamic roomData) {
    final resolved = _resolveNestedString(roomData, const [
      "userStore",
      "odin",
      "user_unique_id",
    ]);
    if (resolved != null && resolved.isNotEmpty) {
      return resolved;
    }

    final fallback = _resolveNestedString(roomData, const [
      "userStore",
      "user",
      "user_unique_id",
    ]);
    if (fallback != null && fallback.isNotEmpty) {
      return fallback;
    }

    return generateRandomNumber(12).toString();
  }

  String? _resolveNestedString(dynamic source, List<String> path) {
    dynamic current = source;
    for (final key in path) {
      if (current is! Map) {
        return null;
      }
      current = current[key];
      if (current == null) {
        return null;
      }
    }
    final value = current.toString().trim();
    return value.isEmpty ? null : value;
  }

  /// 读取用户的唯一ID
  /// - [webRid] 直播间RID
  // ignore: unused_element
  Future<String> _getUserUniqueId(String webRid) async {
    try {
      var webInfo = await _getRoomDataByHtml(webRid);
      return resolveUserUniqueIdFromRoomData(webInfo);
    } catch (e) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      return generateRandomNumber(12).toString();
    }
  }

  /// 进入直播间前需要先获取cookie
  /// - [webRid] 直播间RID
  Future<String> _getWebCookie(
    String webRid, {
    CoreCancellation? cancellation,
  }) async {
    _throwIfCancelled(cancellation);
    final requestHeaders = Map<String, dynamic>.from(await getRequestHeaders());
    _throwIfCancelled(cancellation);
    final baseCookie = _getCookieHeaderValue(requestHeaders);
    final cacheKey = "$webRid|${baseCookie.hashCode}";
    final cachedAt = _webCookieCacheAt[cacheKey];
    final cachedValue = _webCookieCache[cacheKey];
    if (cachedAt != null &&
        cachedValue != null &&
        DateTime.now().difference(cachedAt) < _webCookieCacheTtl) {
      _logDebug("_getWebCookie($webRid) 使用缓存");
      return cachedValue;
    }
    final stopwatch = Stopwatch()..start();
    requestHeaders["Referer"] = "https://live.douyin.com/$webRid";
    dynamic headResp;
    try {
      headResp = await HttpClient.instance.head(
        "https://live.douyin.com/$webRid",
        header: requestHeaders,
        cancellation: cancellation,
      );
    } catch (e) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      if (baseCookie.isNotEmpty) {
        _logDebug("获取直播间 Web Cookie 的 HEAD 请求失败，使用已保存 Cookie 继续：$e");
        _webCookieCache[cacheKey] = baseCookie;
        _webCookieCacheAt[cacheKey] = DateTime.now();
        _logElapsed("_getWebCookie($webRid) fallback", stopwatch);
        return baseCookie;
      }
      rethrow;
    }
    _throwIfCancelled(cancellation);
    if (headResp.statusCode == 444) {
      throw CoreError("", statusCode: 444, kind: CoreErrorKind.http);
    }
    var dyCookie = "";
    if (baseCookie.isNotEmpty) {
      dyCookie = _ensureCookieEndsWithSemicolon(baseCookie);
    }
    headResp.headers["set-cookie"]?.forEach((element) {
      var cookie = element.split(";")[0];
      if (cookie.contains("ttwid")) {
        dyCookie += "$cookie;";
      }
      if (cookie.contains("__ac_nonce")) {
        dyCookie += "$cookie;";
      }
      if (cookie.contains("msToken")) {
        dyCookie += "$cookie;";
      }
    });
    _webCookieCache[cacheKey] = dyCookie;
    _webCookieCacheAt[cacheKey] = DateTime.now();
    _logElapsed("_getWebCookie($webRid)", stopwatch);
    return dyCookie;
  }

  /// 通过webRid获取直播间Web信息
  /// - [webRid] 直播间RID
  Future<Map> _getRoomDataByHtml(
    String webRid, {
    CoreCancellation? cancellation,
  }) async {
    final stopwatch = Stopwatch()..start();
    var dyCookie = await _getWebCookie(webRid, cancellation: cancellation);
    // HEAD has completed; avoid beginning the HTML GET after cancellation.
    _throwIfCancelled(cancellation);
    final requestStopwatch = Stopwatch()..start();
    var result = await HttpClient.instance.getText(
      "https://live.douyin.com/$webRid",
      queryParameters: {},
      header: {
        "Authority": kDefaultAuthority,
        "Referer": kDefaultReferer,
        "Cookie": dyCookie,
        "User-Agent": kDefaultUserAgent,
      },
      cancellation: cancellation,
    );
    _throwIfCancelled(cancellation);
    _logElapsed("_getRoomDataByHtml($webRid) request", requestStopwatch);
    final parseStopwatch = Stopwatch()..start();
    if (result.trim().isEmpty) {
      throw CoreError("抖音直播间页面返回为空，请稍后再试", kind: CoreErrorKind.response);
    }
    if (!result.contains(r'\"state\"')) {
      throw CoreError(
        "抖音直播间页面数据不可用，可能是访问受限或页面结构已变化",
        kind: CoreErrorKind.response,
      );
    }

    var renderData = RegExp(
          r'\{\\"state\\":\{\\"appStore.*?\]\\n',
        ).firstMatch(result)?.group(0) ??
        "";
    if (renderData.isEmpty) {
      throw CoreError("抖音直播间页面数据解析失败，请稍后再试", kind: CoreErrorKind.response);
    }
    var str = renderData
        .trim()
        .replaceAll('\\"', '"')
        .replaceAll(r"\\", r"\")
        .replaceAll(']\\n', "");
    dynamic renderDataJson;
    try {
      renderDataJson = json.decode(str);
    } catch (e) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      throw CoreError(
        "抖音直播间页面数据解析失败，请稍后再试",
        kind: CoreErrorKind.response,
        cause: e,
      );
    }
    final state = renderDataJson["state"];
    if (state is! Map) {
      throw CoreError("抖音直播间页面状态数据异常", kind: CoreErrorKind.response);
    }
    _logElapsed("_getRoomDataByHtml($webRid) parse", parseStopwatch);
    _logElapsed("_getRoomDataByHtml($webRid)", stopwatch);
    return state;
  }

  /// 通过webRid获取直播间Web信息
  /// - [webRid] 直播间RID
  Future<Map> _getRoomDataByApi(String webRid) async {
    final stopwatch = Stopwatch()..start();
    String serverUrl = "https://live.douyin.com/webcast/room/web/enter/";

    // 提前获取 headers
    var requestHeader = await getRequestHeaders();

    // 使用动态 Referer（包含房间号，参考 DouyinLiveRecorder）
    requestHeader["Referer"] = "https://live.douyin.com/$webRid";

    var uri = Uri.parse(serverUrl).replace(
      scheme: "https",
      port: 443,
      queryParameters: {
        "aid": '6383',
        "app_name": "douyin_web",
        "live_id": '1',
        "device_platform": "web",
        "language": "zh-CN",
        "browser_language": "zh-CN",
        "browser_platform": "Win32",
        "browser_name": "Chrome",
        "browser_version": "125.0.0.0",
        "web_rid": webRid,
        "msToken": "",
      },
    );
    final signStopwatch = Stopwatch()..start();
    var requestUrl = _abogusSigner(uri.toString(), kDefaultUserAgent);
    _logElapsed("_getRoomDataByApi($webRid) a_bogus", signStopwatch);

    final requestStopwatch = Stopwatch()..start();
    var result = await HttpClient.instance.getJson(
      requestUrl,
      header: requestHeader,
    );
    _logElapsed("_getRoomDataByApi($webRid) request", requestStopwatch);

    if (result is! Map) {
      throw Exception("抖音接口返回格式异常");
    }

    final statusCode = _parseDouyinStatus(result["status_code"]);
    if (statusCode != null && statusCode != 0) {
      throw CoreError("抖音直播间接口访问受限，请稍后再试", statusCode: statusCode);
    }
    final data = result["data"];
    if (data is! Map) {
      throw CoreError("抖音直播间数据为空，请稍后再试");
    }

    _logElapsed("_getRoomDataByApi($webRid)", stopwatch);
    return data;
  }

  /// 通过roomId获取直播间信息
  /// - [roomId] 直播间ID
  Future<Map> _getRoomDataByRoomId(
    String roomId, {
    String? secUserId,
  }) async {
    var result = await HttpClient.instance.getJson(
      'https://webcast.amemv.com/webcast/room/reflow/info/',
      queryParameters: {
        "type_id": 0,
        "live_id": 1,
        "room_id": roomId,
        "sec_user_id": secUserId ?? "",
        "version_code": "99.99.99",
        "app_id": 6383,
      },
      header: await getRequestHeaders(),
    );
    if (result is! Map) {
      throw CoreError(
        "抖音直播间接口返回格式异常",
        kind: CoreErrorKind.response,
      );
    }

    final rawStatusCode = result["status_code"];
    if (rawStatusCode != null) {
      final statusCode = rawStatusCode is int
          ? rawStatusCode
          : rawStatusCode is num &&
                  rawStatusCode.isFinite &&
                  rawStatusCode % 1 == 0
              ? rawStatusCode.toInt()
              : rawStatusCode is String
                  ? int.tryParse(rawStatusCode.trim())
                  : null;
      if (statusCode == null) {
        throw CoreError(
          "抖音直播间接口状态码格式异常",
          kind: CoreErrorKind.response,
        );
      }
      if (statusCode != 0) {
        throw CoreError(
          "抖音直播间接口访问受限，请稍后再试",
          statusCode: statusCode,
        );
      }
    }

    final data = result["data"];
    if (data != null && data is! Map) {
      throw CoreError(
        "抖音直播间接口数据格式异常",
        kind: CoreErrorKind.response,
      );
    }
    final room = data is Map ? data["room"] : null;
    if (room != null && room is! Map) {
      throw CoreError(
        "抖音直播间接口房间格式异常",
        kind: CoreErrorKind.response,
      );
    }
    return result;
  }

  Map? _roomFromRoomData(Map? roomData) {
    final data = roomData?["data"];
    if (data is! Map) {
      return null;
    }
    final room = data["room"];
    return room is Map ? room : null;
  }

  /// Extracts the room snapshot embedded in the React Server Components
  /// payload returned by the mobile/share reflow page.
  Future<Map?> _getRoomDataByReflowHtml(String roomId) async {
    final headers = Map<String, dynamic>.from(await getRequestHeaders());
    headers["Referer"] = "https://live.douyin.com/";
    final html = await HttpClient.instance.getText(
      "https://webcast.amemv.com/douyin/webcast/reflow/$roomId",
      header: headers,
    );
    final room = _roomFromReflowHtml(html);
    return room == null
        ? null
        : <String, dynamic>{
            "data": {"room": room}
          };
  }

  Map? _roomFromReflowHtml(String html) {
    final scripts = RegExp(
      r'self\.__rsc_f\.push\(\[1,"((?:\\.|[^"\\])*)"\]\)',
      dotAll: true,
    ).allMatches(html);
    for (final script in scripts) {
      try {
        final encoded = jsonDecode('"${script.group(1)}"');
        if (encoded is! String) continue;
        final payloadStart = encoded.indexOf('[');
        if (payloadStart < 0) continue;
        final payload = jsonDecode(encoded.substring(payloadStart));
        final room = _findReflowRoom(payload);
        if (room != null) {
          return _normalizeReflowKeys(room);
        }
      } catch (_) {
        // Continue with the other RSC chunks. A page can contain unrelated
        // chunks before the one carrying the room data.
      }
    }
    return null;
  }

  Map? _findReflowRoom(dynamic value) {
    if (value is Map) {
      final data = value["data"];
      if (data is Map &&
          data["room"] is Map &&
          (data["room"] as Map).isNotEmpty) {
        return data["room"] as Map;
      }
      for (final child in value.values) {
        final room = _findReflowRoom(child);
        if (room != null) return room;
      }
    } else if (value is Iterable) {
      for (final child in value) {
        final room = _findReflowRoom(child);
        if (room != null) return room;
      }
    }
    return null;
  }

  Map _normalizeReflowKeys(Map value) {
    return value.map((key, child) {
      final normalizedKey = key is String
          ? key.replaceAllMapped(
              RegExp(r'([a-z0-9])([A-Z])'),
              (match) => '${match.group(1)}_${match.group(2)!.toLowerCase()}',
            )
          : key;
      return MapEntry(normalizedKey, _normalizeReflowValue(child));
    });
  }

  dynamic _normalizeReflowValue(dynamic value) {
    if (value is Map) return _normalizeReflowKeys(value);
    if (value is List) {
      return value.map(_normalizeReflowValue).toList(growable: false);
    }
    return value;
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualites({
    required LiveRoomDetail detail,
  }) async {
    final stopwatch = Stopwatch()..start();
    final byStream = <(String?, String?), LivePlayQuality>{};
    void addQuality(Map quality, String? flv, String? hls) {
      final urls = [
        if (flv != null && flv.isNotEmpty) flv,
        if (hls != null && hls.isNotEmpty) hls,
      ];
      if (urls.isEmpty) return;
      final streams = (_qualityStreamKey(flv), _qualityStreamKey(hls));
      final level = quality["level"] as int;
      // A higher label can be an alias for the same lower-quality stream.
      final existing = byStream[streams];
      if (existing == null || level < existing.sort) {
        byStream[streams] = LivePlayQuality(
          quality: quality["name"],
          sort: level,
          data: urls,
        );
      }
    }

    try {
      var liveCoreData = detail.data["live_core_sdk_data"];

      if (liveCoreData == null) {
        return [];
      }

      var pullData = liveCoreData["pull_data"];

      if (pullData == null) {
        return [];
      }

      var options = pullData["options"];

      var qulityList = options?["qualities"];

      var streamData = pullData["stream_data"]?.toString() ?? "";

      if (!streamData.startsWith('{')) {
        var flvList =
            (detail.data["flv_pull_url"] as Map).values.cast<String>().toList();
        var hlsList = (detail.data["hls_pull_url_map"] as Map)
            .values
            .cast<String>()
            .toList();
        for (var quality in qulityList) {
          int level = quality["level"];
          final flvIndex = flvList.length - level;
          final hlsIndex = hlsList.length - level;
          addQuality(
            quality,
            flvIndex >= 0 && flvIndex < flvList.length
                ? flvList[flvIndex]
                : null,
            hlsIndex >= 0 && hlsIndex < hlsList.length
                ? hlsList[hlsIndex]
                : null,
          );
        }
      } else {
        var qualityData = json.decode(streamData)["data"] as Map;

        for (var quality in qulityList) {
          final main = qualityData[quality["sdk_key"]]?["main"];
          addQuality(
            quality,
            main?["flv"]?.toString(),
            main?["hls"]?.toString(),
          );
        }
      }
    } catch (e, stackTrace) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      CoreLog.error(e);
      CoreLog.error(stackTrace);
    }
    final qualities = byStream.values.toList()
      ..sort((a, b) => b.sort.compareTo(a.sort));
    _logDebug("获取到的画质列表: ${qualities.map((q) => q.quality).toList()}");
    _logElapsed("getPlayQualites(${detail.roomId})", stopwatch);
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) async {
    final stopwatch = Stopwatch()..start();
    // 返回列表的副本，防止外部 clear() 影响原始数据
    final result = LivePlayUrl(urls: List<String>.from(quality.data));
    _logElapsed("getPlayUrls(${detail.roomId}, ${quality.quality})", stopwatch);
    return result;
  }

  static String? _qualityStreamKey(String? url) {
    if (url == null || url.isEmpty) return null;
    try {
      final id = Uri.tryParse(url)?.queryParameters['unique_id'];
      if (id != null && id.isNotEmpty) return 'id:$id';
    } on FormatException {
      // Some CDN URLs contain malformed percent escapes.
    }
    return 'url:$url';
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    _throwIfCancelled(cancellation);
    // Douyin's live-search endpoint requires a warm, authenticated web
    // session. The built-in ttwid remains useful for playback, but it cannot
    // unlock search and anonymous preflights only add another rate-limitable
    // request.
    final configuredCookie = DouyinCookieHelper.normalizeInput(cookie);
    final expiry = DouyinCookieHelper.parseExpiry(configuredCookie);
    if (!DouyinCookieHelper.hasLoginSession(configuredCookie) ||
        (expiry != null && !expiry.isAfter(DateTime.now()))) {
      throw _douyinSearchAuthError();
    }
    String serverUrl = "https://www.douyin.com/aweme/v1/web/live/search/";
    var uri = Uri.parse(serverUrl).replace(
      scheme: "https",
      port: 443,
      queryParameters: {
        "device_platform": "webapp",
        "aid": "6383",
        "channel": "channel_pc_web",
        "search_channel": "aweme_live",
        "keyword": keyword,
        // Match the live-tab request context used by Douyin's web client and
        // by the current upstream implementation.
        "search_source": "switch_tab",
        "query_correct_type": "1",
        "is_filter_search": "0",
        "from_group_id": "",
        "offset": ((page - 1) * 10).toString(),
        "count": "10",
        "need_filter_settings": page == 1 ? "1" : "0",
        "list_type": "single",
        "pc_client_type": "1",
        "version_code": "170400",
        "version_name": "17.4.0",
        "update_version_code": "170400",
        "cookie_enabled": "true",
        "screen_width": "1980",
        "screen_height": "1080",
        "browser_language": "zh-CN",
        "browser_platform": "Win32",
        "browser_name": "Edge",
        "browser_version": "125.0.0.0",
        "browser_online": "true",
        "engine_name": "Blink",
        "engine_version": "125.0.0.0",
        "os_name": "Windows",
        "os_version": "10",
        "cpu_core_num": "12",
        "device_memory": "8",
        "platform": "PC",
        "downlink": "10",
        "effective_type": "4g",
        "round_trip_time": "100",
      },
    );
    final requestHeaders = await getRequestHeaders();
    var dyCookie = "";
    final savedCookie = _getCookieHeaderValue(requestHeaders);
    if (savedCookie.isNotEmpty) {
      dyCookie = _ensureCookieEndsWithSemicolon(savedCookie);
    }
    final configuredCookies = _parseCookieValue(savedCookie);
    uri = uri.replace(
      queryParameters: {
        ...uri.queryParameters,
        ..._searchSessionQueryParameters(configuredCookies),
      },
    );
    _throwIfCancelled(cancellation);
    late final String requestUrl;
    try {
      requestUrl = _abogusSigner(uri.toString(), kSearchUserAgent);
    } catch (error) {
      throw CoreError(
        "抖音直播搜索请求签名失败",
        kind: CoreErrorKind.search,
        cause: error,
      );
    }
    _throwIfCancelled(cancellation);

    // The live-search payload can be large. Dio's automatic JSON transformer
    // has been observed to fail with DioExceptionType.unknown on Windows
    // before exposing the HTTP response. Read the response as text and decode
    // it here so a valid payload is not reported as a network failure.
    final responseText = await HttpClient.instance.getText(
      requestUrl,
      queryParameters: {},
      header: {
        "Authority": 'www.douyin.com',
        'accept': 'application/json, text/plain, */*',
        'accept-language': 'zh-CN,zh;q=0.9,en;q=0.8',
        'cookie': dyCookie,
        'origin': 'https://www.douyin.com',
        'priority': 'u=1, i',
        'referer':
            'https://www.douyin.com/search/${Uri.encodeComponent(keyword)}?type=live',
        'sec-ch-ua':
            '"Microsoft Edge";v="125", "Chromium";v="125", "Not.A/Brand";v="24"',
        'sec-ch-ua-mobile': '?0',
        'sec-ch-ua-platform': '"Windows"',
        'sec-fetch-dest': 'empty',
        'sec-fetch-mode': 'cors',
        'sec-fetch-site': 'same-origin',
        'user-agent': kSearchUserAgent,
      },
      cancellation: cancellation,
    );
    _throwIfCancelled(cancellation);
    final normalizedResponse =
        responseText.trimLeft().replaceFirst('\ufeff', '');
    dynamic result;
    int? statusCode;
    dynamic responseData;
    if (normalizedResponse.isEmpty || normalizedResponse == 'blocked') {
      final upstreamResult = await _trySearchWithUpstreamCompatibility(
        uri: uri,
        keyword: keyword,
        savedCookie: savedCookie,
        cancellation: cancellation,
      );
      if (upstreamResult == null) {
        throw DouyinSearchAuthError(
          DouyinSearchAuthFailureReason.challenge,
        );
      }
      result = upstreamResult;
      statusCode = 0;
      responseData = upstreamResult["data"];
    }
    if (result == null) {
      try {
        result = json.decode(normalizedResponse);
      } catch (error) {
        final lowerResponse = normalizedResponse.toLowerCase();
        if (lowerResponse.startsWith('<!doctype html') ||
            lowerResponse.startsWith('<html') ||
            lowerResponse.contains('__ac_nonce') ||
            lowerResponse.contains('captcha')) {
          throw DouyinSearchAuthError(
            DouyinSearchAuthFailureReason.challenge,
          );
        }
        throw _invalidDouyinSearchResponse(error);
      }
      if (result is! Map) {
        throw _invalidDouyinSearchResponse();
      }
      statusCode = int.tryParse(result["status_code"]?.toString() ?? "");
      responseData = result["data"];
    }
    _logDebug(
      "抖音搜索主请求：status=${statusCode ?? 'missing'}，"
      "data=${responseData is List ? responseData.length : 'invalid'}，"
      "has_more=${result['has_more'] ?? 'missing'}",
    );
    if (statusCode == 2483) {
      throw _douyinSearchAuthError();
    }
    if (statusCode != null && statusCode != 0) {
      final upstreamResult = await _trySearchWithUpstreamCompatibility(
        uri: uri,
        keyword: keyword,
        savedCookie: savedCookie,
        cancellation: cancellation,
      );
      if (upstreamResult == null) {
        throw CoreError("抖音直播搜索被限制，请稍后再试", kind: CoreErrorKind.search);
      }
      result = upstreamResult;
      statusCode = 0;
      responseData = upstreamResult["data"];
    }
    if (statusCode == 0 && responseData is List && responseData.isEmpty) {
      final upstreamResult = await _trySearchWithUpstreamCompatibility(
        uri: uri,
        keyword: keyword,
        savedCookie: savedCookie,
        cancellation: cancellation,
      );
      if (upstreamResult == null) {
        throw CoreError(
          "抖音直播搜索返回空结果，可能触发风控，请重新登录后再试",
          kind: CoreErrorKind.search,
        );
      }
      result = upstreamResult;
      statusCode = 0;
      responseData = upstreamResult["data"];
      if (responseData is! List || responseData.isEmpty) {
        throw CoreError(
          "抖音直播搜索返回空结果，可能触发风控，请重新登录后再试",
          kind: CoreErrorKind.search,
        );
      }
    }
    final data = responseData;
    if (data is! List) {
      throw _invalidDouyinSearchResponse();
    }
    var items = <LiveRoomItem>[];
    for (final item in data.take(10)) {
      if (item is! Map || item["lives"] is! Map) {
        throw _invalidDouyinSearchResponse();
      }
      final rawData = item["lives"]["rawdata"];
      if (rawData is! String || rawData.isEmpty) {
        throw _invalidDouyinSearchResponse();
      }
      dynamic itemData;
      try {
        itemData = json.decode(rawData);
      } catch (e) {
        if (e is CoreCancelledError) {
          rethrow;
        }
        throw _invalidDouyinSearchResponse(e);
      }
      if (itemData is! Map ||
          itemData["owner"] is! Map ||
          itemData["cover"] is! Map ||
          itemData["stats"] is! Map ||
          itemData["cover"]["url_list"] is! List ||
          (itemData["cover"]["url_list"] as List).isEmpty) {
        throw _invalidDouyinSearchResponse();
      }
      var roomItem = LiveRoomItem(
        roomId: itemData["owner"]["web_rid"].toString(),
        title: itemData["title"].toString(),
        cover: itemData["cover"]["url_list"][0].toString(),
        userName: itemData["owner"]["nickname"].toString(),
        online: int.tryParse(itemData["stats"]["total_user"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    final responseHasMore = int.tryParse(result["has_more"]?.toString() ?? "");
    final hasMore =
        responseHasMore == null ? items.length >= 10 : responseHasMore > 0;
    _logDebug("抖音搜索解析完成：rooms=${items.length}，hasMore=$hasMore");
    return LiveSearchRoomResult(hasMore: hasMore, items: items);
  }

  Future<Map<dynamic, dynamic>?> _trySearchWithUpstreamCompatibility({
    required Uri uri,
    required String keyword,
    required String savedCookie,
    CoreCancellation? cancellation,
  }) async {
    try {
      final upstreamResult = await _retrySearchWithUpstreamStrategy(
        uri: uri,
        keyword: keyword,
        savedCookie: savedCookie,
        cancellation: cancellation,
      );
      final upstreamStatus = int.tryParse(
        upstreamResult["status_code"]?.toString() ?? "",
      );
      final upstreamData = upstreamResult["data"];
      _logDebug(
        "抖音搜索上游兼容重试：status=${upstreamStatus ?? 'missing'}，"
        "data=${upstreamData is List ? upstreamData.length : 'invalid'}，"
        "has_more=${upstreamResult['has_more'] ?? 'missing'}",
      );
      if (upstreamStatus == 0 &&
          upstreamData is List &&
          upstreamData.isNotEmpty) {
        return upstreamResult;
      }
    } catch (error) {
      if (error is CoreCancelledError) {
        rethrow;
      }
      _logDebug("抖音搜索上游兼容重试失败：${error.runtimeType}");
    }
    return null;
  }

  Future<Map<dynamic, dynamic>> _retrySearchWithUpstreamStrategy({
    required Uri uri,
    required String keyword,
    required String savedCookie,
    CoreCancellation? cancellation,
  }) async {
    _throwIfCancelled(cancellation);
    final upstreamCookie = _ensureCookieEndsWithSemicolon(savedCookie);

    final query = <String, String>{...uri.queryParameters}
      ..remove('msToken')
      ..remove('verifyFp')
      ..remove('fp')
      ..remove('a_bogus')
      ..remove('need_filter_settings')
      ..remove('list_type')
      ..remove('update_version_code');
    final upstreamUri = uri.replace(queryParameters: query);
    final responseText = await HttpClient.instance.getText(
      upstreamUri.toString(),
      queryParameters: {},
      header: {
        'Authority': 'www.douyin.com',
        'accept': 'application/json, text/plain, */*',
        'accept-language': 'zh-CN,zh;q=0.9,en;q=0.8',
        'cookie': upstreamCookie,
        'priority': 'u=1, i',
        'referer':
            'https://www.douyin.com/search/${Uri.encodeComponent(keyword)}?type=live',
        'sec-ch-ua':
            '"Microsoft Edge";v="125", "Chromium";v="125", "Not.A/Brand";v="24"',
        'sec-ch-ua-mobile': '?0',
        'sec-ch-ua-platform': '"Windows"',
        'sec-fetch-dest': 'empty',
        'sec-fetch-mode': 'cors',
        'sec-fetch-site': 'same-origin',
        'user-agent': kSearchUserAgent,
      },
      cancellation: cancellation,
    );
    _throwIfCancelled(cancellation);
    final normalized = responseText.trimLeft().replaceFirst('\ufeff', '');
    final decoded = json.decode(normalized);
    if (decoded is! Map) {
      throw _invalidDouyinSearchResponse();
    }
    return decoded;
  }

  String _getCookieHeaderValue(Map<String, dynamic> requestHeaders) {
    return (requestHeaders["Cookie"] ?? requestHeaders["cookie"] ?? "")
        .toString()
        .trim();
  }

  String _ensureCookieEndsWithSemicolon(String value) {
    final cookie = value.trim();
    if (cookie.isEmpty || cookie.endsWith(";")) {
      return cookie;
    }
    return "$cookie;";
  }

  Map<String, String> _searchSessionQueryParameters(
    Map<String, String> cookies,
  ) {
    final result = <String, String>{};
    final cookieWebId = _firstCookieValue(
      cookies,
      const ['tt_webid', 'tt_webid_v2', 'webid'],
    );
    result['webid'] =
        _isValidWebId(cookieWebId) ? cookieWebId! : _fallbackSearchWebId;

    final msToken = _firstCookieValue(cookies, const ['msToken']);
    if (msToken != null && msToken.isNotEmpty) {
      // DouyinSign reuses an existing msToken when present, keeping the
      // a_bogus signature bound to the browser session that issued the Cookie.
      result['msToken'] = msToken;
    }

    final verifyFp = _firstCookieValue(
      cookies,
      const ['s_v_web_id', 'verifyFp', 'verify_fp'],
    );
    if (verifyFp != null && verifyFp.isNotEmpty) {
      result['verifyFp'] = verifyFp;
      result['fp'] = verifyFp;
    }
    return result;
  }

  String? _firstCookieValue(
    Map<String, String> cookies,
    List<String> candidates,
  ) {
    for (final candidate in candidates) {
      final normalized = candidate.toLowerCase();
      for (final entry in cookies.entries) {
        if (entry.key.toLowerCase() == normalized && entry.value.isNotEmpty) {
          return entry.value;
        }
      }
    }
    return null;
  }

  bool _isValidWebId(String? value) {
    return value != null && RegExp(r'^\d{16,22}$').hasMatch(value);
  }

  String _generateSearchWebId() {
    final random = Random.secure();
    return '7${List.generate(18, (_) => random.nextInt(10)).join()}';
  }

  DouyinSearchAuthError _douyinSearchAuthError() {
    final configuredCookie = DouyinCookieHelper.normalizeInput(cookie).trim();
    if (configuredCookie.isEmpty) {
      return DouyinSearchAuthError(
        DouyinSearchAuthFailureReason.missingCookie,
      );
    }
    if (DouyinCookieHelper.isOnlyTtwid(configuredCookie)) {
      return DouyinSearchAuthError(
        DouyinSearchAuthFailureReason.onlyTtwid,
      );
    }
    if (!DouyinCookieHelper.hasLoginSession(configuredCookie)) {
      return DouyinSearchAuthError(
        DouyinSearchAuthFailureReason.incompleteCookie,
      );
    }
    final expiry = DouyinCookieHelper.parseExpiry(configuredCookie);
    if (expiry != null && !expiry.isAfter(DateTime.now())) {
      return DouyinSearchAuthError(DouyinSearchAuthFailureReason.expired);
    }
    return DouyinSearchAuthError(DouyinSearchAuthFailureReason.rejected);
  }

  CoreError _invalidDouyinSearchResponse([Object? cause]) {
    return CoreError(
      "抖音直播搜索响应格式异常",
      kind: CoreErrorKind.response,
      cause: cause,
    );
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    final result = await searchRooms(
      keyword,
      page: page,
      cancellation: cancellation,
    );
    _throwIfCancelled(cancellation);
    final lowerKeyword = keyword.trim().toLowerCase();
    final rooms = result.items.toList()
      ..sort((a, b) {
        final aMatched = a.userName.toLowerCase().contains(lowerKeyword);
        final bMatched = b.userName.toLowerCase().contains(lowerKeyword);
        if (aMatched != bMatched) {
          return aMatched ? -1 : 1;
        }
        return b.online.compareTo(a.online);
      });
    final seenRoomIds = <String>{};
    return LiveSearchAnchorResult(
      items: rooms
          .where((room) => seenRoomIds.add(room.roomId))
          .take(10)
          .map(
            (room) => LiveAnchorItem(
              roomId: room.roomId,
              userName: room.userName,
              avatar: "",
              liveStatus: true,
            ),
          )
          .toList(),
      metadata: LiveSearchMetadata(
        continuation: result.metadata.continuation,
        origin: SearchOrigin.derived,
        fieldSources: const <String, SearchFieldSource>{
          "avatar": SearchFieldSource.unavailable,
          "liveStatus": SearchFieldSource.derived,
        },
      ),
    );
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    final targetId = roomId.trim();
    if (targetId.isEmpty) {
      return false;
    }
    LiveRoomDetail? resolvedDetail;
    try {
      final status = await _tryGetLiveStatus(targetId);
      if (status == true) {
        return true;
      }
      resolvedDetail = await getRoomDetail(roomId: targetId);
      if (resolvedDetail.status) {
        return true;
      }
      if (status != null) {
        return status;
      }
      return resolvedDetail.status;
    } catch (e) {
      if (e is CoreCancelledError) {
        rethrow;
      }
      if (e is CoreError && e.statusCode == 444) {
        rethrow;
      }
      if (resolvedDetail != null) {
        return resolvedDetail.status;
      }
      CoreLog.error(e);
      return false;
    }
  }

  Future<bool?> _tryGetLiveStatus(String targetId) async {
    final attempts = <Future<bool?> Function()>[];
    if (targetId.length <= 16) {
      attempts.add(() => _getLiveStatusByWebRid(targetId));
      attempts.add(() => _getLiveStatusByRoomId(targetId));
    } else {
      attempts.add(() => _getLiveStatusByRoomId(targetId));
      attempts.add(() => _getLiveStatusByWebRid(targetId));
    }

    Object? lastError;
    for (var i = 0; i < attempts.length; i++) {
      try {
        final status = await attempts[i]();
        if (status != null) return status;
      } catch (e) {
        if (e is CoreCancelledError) {
          rethrow;
        }
        if (e is CoreError && e.statusCode == 444) {
          rethrow;
        }
        lastError = e;
        if (i == 0) {
          _logDebug("getLiveStatus($targetId) 第1路失败，尝试第2路：$e");
        }
      }
    }

    if (lastError != null) {
      CoreLog.error(lastError);
    }
    return null;
  }

  Future<bool?> _getLiveStatusByWebRid(String webRid) async {
    final data = await _getRoomDataByApi(webRid);
    final roomList = data["data"];
    if (roomList is List && roomList.isNotEmpty) {
      final roomData = roomList.first;
      return _isDouyinLiveStatus(roomData);
    }
    throw CoreError("抖音直播状态数据为空");
  }

  Future<bool?> _getLiveStatusByRoomId(String roomId) async {
    final roomData = await _getRoomDataByRoomId(roomId);
    final room = _roomFromRoomData(roomData);
    if (room == null || room.isEmpty) {
      return null;
    }
    final status = _parseDouyinStatus(
      room["status"] ?? room["live_status"] ?? room["room_status"],
    );
    if (status == null) {
      return null;
    }
    if (status == 4) {
      final webRid = room["owner"]?["web_rid"]?.toString().trim() ?? "";
      if (webRid.isNotEmpty) {
        return _getLiveStatusByWebRid(webRid);
      }
    }
    if (status == 2) return true;
    if (status == 4) return false;
    return null;
  }

  bool? _isDouyinLiveStatus(dynamic data) {
    if (data is! Map) {
      return null;
    }
    final candidates = <dynamic>[
      data["status"],
      data["live_status"],
      data["room_status"],
      data["status_str"],
    ];
    for (final candidate in candidates) {
      final parsed = _parseDouyinStatus(candidate);
      if (parsed == 2) return true;
      if (parsed == 4) return false;
    }
    return null;
  }

  int? _parseDouyinStatus(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.isFinite && value % 1 == 0 ? value.toInt() : null;
    }
    if (value is String) {
      return int.tryParse(value.trim());
    }
    if (value is Map) {
      for (final key in const ["status", "live_status", "room_status"]) {
        final parsed = _parseDouyinStatus(value[key]);
        if (parsed != null) {
          return parsed;
        }
      }
    }
    return null;
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({
    required String roomId,
    LiveRoomDetail? detail,
  }) {
    return Future.value(<LiveSuperChatMessage>[]);
  }

  @override
  Future<List<LiveContributionRankItem>> getContributionRank({
    required String roomId,
    LiveRoomDetail? detail,
  }) async {
    final roomDetail = detail ?? await getRoomDetail(roomId: roomId);
    final webRid = roomDetail.roomId.isNotEmpty ? roomDetail.roomId : roomId;
    final danmakuArgs = roomDetail.danmakuData is DouyinDanmakuArgs
        ? roomDetail.danmakuData as DouyinDanmakuArgs
        : null;

    final roomInfo = await _getRoomDataByApi(webRid);
    final roomList = (roomInfo["data"] as List?) ?? const [];
    if (roomList.isEmpty) {
      return [];
    }
    final roomData = roomList.first;
    final owner = roomData["owner"] ?? roomInfo["user"] ?? {};
    final anchorId =
        owner["id_str"]?.toString() ?? owner["id"]?.toString() ?? "";
    final secAnchorId = owner["sec_uid"]?.toString() ?? "";
    final realRoomId =
        danmakuArgs?.roomId ?? roomData["id_str"]?.toString() ?? "";
    if (anchorId.isEmpty || secAnchorId.isEmpty || realRoomId.isEmpty) {
      return [];
    }

    final requestHeader = await getRequestHeaders();
    requestHeader["Referer"] = "https://live.douyin.com/$webRid";

    final uri =
        Uri.parse("https://live.douyin.com/webcast/ranklist/audience/").replace(
      queryParameters: {
        "aid": "6383",
        "app_name": "douyin_web",
        "live_id": "1",
        "device_platform": "web",
        "language": "zh-CN",
        "enter_from": "link_share",
        "cookie_enabled": "true",
        "screen_width": "1920",
        "screen_height": "1080",
        "browser_language": "zh-CN",
        "browser_platform": "Win32",
        "browser_name": "Chrome",
        "browser_version": "125.0.0.0",
        "os_name": "Windows",
        "os_version": "10",
        "webcast_sdk_version": "2450",
        "room_id": realRoomId,
        "anchor_id": anchorId,
        "sec_anchor_id": secAnchorId,
        "ignoreToast": "true",
        "rank_type": "30",
        "msToken": "",
      },
    );
    final requestUrl = _abogusSigner(
      uri.toString(),
      kDefaultUserAgent,
    );
    final result = await HttpClient.instance.getJson(
      requestUrl,
      header: requestHeader,
    );
    final items = (result["data"]?["ranks"] as List?) ?? const [];
    final scores = items.map((item) => _resolveDouyinRankScore(item)).toList();
    final hasScores = scores.any((s) => s.text.isNotEmpty && s.text != "0");
    return items
        .asMap()
        .entries
        .map((entry) {
          final item = entry.value;
          final user = item["user"] ?? {};
          final payGrade = user["pay_grade"] ?? {};
          final fansData = user["fans_club"]?["data"] ?? {};
          final userLevel = int.tryParse(payGrade["level"].toString());
          final fansLevel = int.tryParse(fansData["level"].toString());
          final score = scores[entry.key];

          return LiveContributionRankItem(
            rank: _resolveDouyinRank(item, entry.key),
            userName: user["nickname"]?.toString() ?? "",
            avatar: _firstImageUrl(user["avatar_thumb"]),
            scoreText: hasScores ? score.text : "",
            scoreDetail: score.detail,
            userLevel: userLevel,
            userLevelText:
                userLevel == null || userLevel <= 0 ? null : "财富 $userLevel",
            userLevelIcon: _firstImageUrl(payGrade["new_im_icon_with_level"]),
            fansLevel: fansLevel,
            fansName: fansData["club_name"]?.toString(),
            fansIcon: _pickDouyinBadgeIcon(fansData["badge"]?["icons"]),
          );
        })
        .where((item) => item.userName.trim().isNotEmpty)
        .toList();
  }

  int _resolveDouyinRank(Map item, int index) {
    final parsed = int.tryParse(item["rank"]?.toString() ?? "");
    if (parsed == null || parsed <= 0) {
      return index + 1;
    }
    if (parsed == 1 && index > 0) {
      return index + 1;
    }
    return parsed;
  }

  String _firstImageUrl(dynamic data) {
    if (data is! Map) {
      return "";
    }
    final urls = data["url_list"];
    if (urls is List && urls.isNotEmpty) {
      return urls.first.toString();
    }
    return "";
  }

  String? _pickDouyinBadgeIcon(dynamic icons) {
    if (icons is! Map) {
      return null;
    }
    for (final key in const ["4", "3", "2", "1", "0"]) {
      final url = _firstImageUrl(icons[key]);
      if (url.isNotEmpty) {
        return url;
      }
    }
    for (final value in icons.values) {
      final url = _firstImageUrl(value);
      if (url.isNotEmpty) {
        return url;
      }
    }
    return null;
  }

  static final _rankNumber = RegExp(r'^(?:贡献值?\s*[:：]?\s*)?(\d+(?:\.\d+)?)');

  String _rankScoreText(dynamic value) {
    final text = value?.toString().trim() ?? "";
    final number = _rankNumber.firstMatch(text.replaceAll(",", ""))?.group(1);
    if (number == null) return "";
    return num.parse(number) == 0 ? "0" : text;
  }

  ({String text, String? detail}) _resolveDouyinRankScore(Map item) {
    final description = item["score_description"]?.toString().trim() ?? "";
    final gap = item["gap_description"]?.toString().trim() ?? "";
    final formatted = _rankScoreText(description);
    // delta 是差值，不能用作个人贡献总额。
    final candidates = [
      _rankScoreText(item["exactly_score"]),
      _rankScoreText(item["score"]),
      formatted,
    ];
    final text = candidates.firstWhere(
      (value) => value.isNotEmpty && value != "0",
      orElse: () => candidates.contains("0") ? "0" : "",
    );
    final detail =
        description != text && description.isNotEmpty && formatted != "0"
            ? description
            : gap;
    return (
      text: text,
      detail: detail.isEmpty || detail == "0" ? null : detail
    );
  }

  //生成指定长度的16进制随机字符串
  String generateRandomString(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(16));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item.toRadixString(16));
    }
    return stringBuffer.toString();
  }

  // 生成随机的数字
  int generateRandomNumber(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(10));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item);
    }
    return int.tryParse(stringBuffer.toString()) ??
        Random().nextInt(1000000000);
  }
}
