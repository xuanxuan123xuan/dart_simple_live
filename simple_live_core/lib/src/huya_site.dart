import 'dart:convert';
import 'dart:math';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:crypto/crypto.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:simple_live_core/src/model/tars/huya_rank.dart';
import 'package:simple_live_core/src/model/tars/get_cdn_token_ex_req.dart';
import 'package:simple_live_core/src/model/tars/get_cdn_token_ex_resp.dart';
import 'package:simple_live_core/src/model/tars/huya_message_board.dart';
import 'package:simple_live_core/src/model/tars/huya_user_id.dart';
import 'package:tars_dart/tars/net/base_tars_http.dart';

export 'model/tars/huya_rank.dart' show HuyaRankType;

class HuyaSite implements LiveSite {
  static const int _huyaSearchPageSize = 100;
  static const _httpsCoverHosts = {
    "anchorpost.msstatic.com",
    "hs-live-cover.msstatic.com",
    "live-cover.msstatic.com",
    "tx-live-cover.msstatic.com",
  };
  static final _coverAuthority =
      RegExp(r'^(http:)?//([^/?#]+)', caseSensitive: false);

  @override
  Future<LiveStatusState> getLiveStatusState({required String roomId}) async {
    try {
      final response = await _getRoomInfo(roomId);
      final room = response["roomInfo"];
      final status = room is Map
          ? int.tryParse(room["eLiveStatus"].toString())
          : null;
      return switch (status) {
        2 => LiveStatusState.live,
        0 || 1 => LiveStatusState.offline,
        _ => LiveStatusState.unknown,
      };
    } on CoreCancelledError {
      rethrow;
    } catch (_) {
      return LiveStatusState.unknown;
    }
  }

  static const baseUrl = "https://m.huya.com/";
  static const Map<int, String> _bussTypeNames = {
    1: "网游",
    2: "单机",
    3: "手游",
    8: "娱乐",
  };
  final String kUserAgent =
      "Mozilla/5.0 (Linux; Android 11; Pixel 5) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/90.0.4430.91 Mobile Safari/537.36 Edg/117.0.0.0";

  static const String HYSDK_UA =
      "HYSDK(Windows, 30000002)_APP(pc_exe&7060000&official)_SDK(trans&2.32.3.5646)";

  static Map<String, String> requestHeaders = {
    'Origin': baseUrl,
    'Referer': baseUrl,
    'User-Agent': HYSDK_UA,
  };

  final BaseTarsHttp tupClient = BaseTarsHttp(
    "https://wup.huya.com",
    "liveui",
    headers: requestHeaders,
  );
  final BaseTarsHttp messageBoardClient = BaseTarsHttp(
    "https://wup.huya.com",
    "wupui",
    headers: requestHeaders,
  );

  late final _rankClient = _createRankClient("liveui");
  late final _extraRankClient = _createRankClient("wupui");

  BaseTarsHttp _createRankClient(String service) => BaseTarsHttp(
        "https://wup.huya.com",
        service,
        headers: requestHeaders,
        timeOut: 10,
      )..dio.options.receiveTimeout = const Duration(seconds: 10);

  String? playUserAgent;
  String _cookie = '';
  DateTime? _expiresAt;
  String get customCookie =>
      _expiresAt?.isAfter(DateTime.now()) == false ? '' : _cookie;

  void setCustomCookie(String cookie, {DateTime? expiresAt}) {
    _cookie = cookie.trim();
    _expiresAt = expiresAt;
  }

  DateTime? _lastHeadlineEmptyLogAt;

  @override
  String id = "huya";

  @override
  String name = "虎牙直播";
  static List<LiveCategory>? _cachedCategories;
  static DateTime? _cachedCategoriesAt;

  @override
  LiveDanmaku getDanmaku() => HuyaDanmaku();

  String? _resolveHuyaCategoryId(Map<dynamic, dynamic> liveInfo) {
    final gid = int.tryParse(liveInfo["iGid"]?.toString() ?? "");
    if (gid != null && gid > 0) {
      return gid.toString();
    }
    final gameId = int.tryParse(liveInfo["iGameId"]?.toString() ?? "");
    if (gameId != null && gameId > 0) {
      return gameId.toString();
    }
    return null;
  }

  String? _resolveHuyaCategoryPic(String? categoryId) {
    if (categoryId == null || categoryId.isEmpty) {
      return null;
    }
    return "https://huyaimg.msstatic.com/cdnimage/game/$categoryId-MS.jpg";
  }

  String? _resolveHuyaParentCategoryId(Map<dynamic, dynamic> liveInfo) {
    final bussType = int.tryParse(liveInfo["iBussType"]?.toString() ?? "");
    if (bussType == null || bussType <= 0) {
      return null;
    }
    return bussType.toString();
  }

  String? _resolveHuyaParentCategoryName(Map<dynamic, dynamic> liveInfo) {
    final bussType = int.tryParse(liveInfo["iBussType"]?.toString() ?? "");
    if (bussType == null) {
      return null;
    }
    return _bussTypeNames[bussType];
  }

  @override
  Future<List<LiveCategory>> getCategores() async {
    final cached = _cachedCategories;
    final cachedAt = _cachedCategoriesAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(minutes: 15)) {
      return cached
          .map(
            (item) => LiveCategory(
              id: item.id,
              name: item.name,
              children: List<LiveSubCategory>.from(item.children),
            ),
          )
          .toList();
    }
    List<LiveCategory> categories = [
      LiveCategory(id: "1", name: "网游", children: []),
      LiveCategory(id: "2", name: "单机", children: []),
      LiveCategory(id: "8", name: "娱乐", children: []),
      LiveCategory(id: "3", name: "手游", children: []),
    ];

    final subCategories =
        await Future.wait(categories.map((item) => getSubCategores(item.id)));
    for (var i = 0; i < categories.length; i += 1) {
      var item = categories[i];
      var items = subCategories[i];
      item.children.addAll(items);
    }
    _cachedCategories = categories
        .map(
          (item) => LiveCategory(
            id: item.id,
            name: item.name,
            children: List<LiveSubCategory>.from(item.children),
          ),
        )
        .toList();
    _cachedCategoriesAt = DateTime.now();
    return categories;
  }

  Future<List<LiveSubCategory>> getSubCategores(String id) async {
    var result = await HttpClient.instance.getJson(
      "https://live.cdn.huya.com/liveconfig/game/bussLive",
      queryParameters: {"bussType": id},
    );

    List<LiveSubCategory> subs = [];
    for (var item in result["data"]) {
      var gid = "";

      if (item["gid"] is Map) {
        gid = item["gid"]["value"].toString().split(",").first;
      } else if (item["gid"] is double) {
        gid = item["gid"].toInt().toString();
      } else if (item["gid"] is int) {
        gid = item["gid"].toString();
      } else {
        gid = item["gid"].toString();
      }

      var subCategory = LiveSubCategory(
        id: gid,
        name: item["gameFullName"].toString(),
        parentId: id,
        pic: "https://huyaimg.msstatic.com/cdnimage/game/$gid-MS.jpg",
      );
      subs.add(subCategory);
    }

    return subs;
  }

  String _roomCoverUrl(Object? value) {
    var cover = value?.toString().trim() ?? "";
    if (cover.isEmpty || cover == "null") {
      return "";
    }

    final source = _coverAuthority.firstMatch(cover);
    if (source != null &&
        _httpsCoverHosts.contains(source.group(2)!.toLowerCase())) {
      // Keep the original path and signed query bytes.
      final schemeLength = source.group(1)?.length ?? 0;
      cover = "https:${cover.substring(schemeLength)}";
    }

    final fragmentIndex = cover.indexOf("#");
    final queryEnd = fragmentIndex == -1 ? cover.length : fragmentIndex;
    if (!cover.substring(0, queryEnd).contains("?")) {
      cover = cover.replaceRange(
        queryEnd,
        queryEnd,
        "?x-oss-process=style/w338_h190&",
      );
    }
    return cover;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(
    LiveSubCategory category, {
    int page = 1,
  }) async {
    var resultText = await HttpClient.instance.getJson(
      "https://www.huya.com/cache.php",
      queryParameters: {
        "m": "LiveList",
        "do": "getLiveListByPage",
        "tagAll": 0,
        "gameId": category.id,
        "page": page,
      },
    );
    var result = json.decode(resultText);
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["datas"]) {
      final cover = _roomCoverUrl(item["screenshot"]);
      var title = item["introduction"]?.toString() ?? "";
      if (title.isEmpty) {
        title = item["roomName"]?.toString() ?? "";
      }

      var roomItem = LiveRoomItem(
        roomId: item["profileRoom"].toString(),
        title: title,
        cover: cover,
        userName: item["nick"].toString(),
        online: int.tryParse(item["totalCount"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    var hasMore = result["data"]["page"] < result["data"]["totalPage"];
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualites({
    required LiveRoomDetail detail,
  }) {
    List<LivePlayQuality> qualities = <LivePlayQuality>[];
    var urlData = detail.data as HuyaUrlDataModel;
    if (urlData.bitRates.isEmpty) {
      urlData.bitRates = [
        HuyaBitRateModel(name: "原画", bitRate: 0),
        HuyaBitRateModel(name: "高清", bitRate: 2000),
      ];
    }
    // if (urlData.lines.isEmpty) {
    //   urlData.lines = [
    //     HuyaLineModel(line: "tx.flv.huya.com", lineType: HuyaLineType.flv,),
    //     HuyaLineModel(line: "bd.flv.huya.com", lineType: HuyaLineType.flv),
    //     HuyaLineModel(line: "al.flv.huya.com", lineType: HuyaLineType.flv),
    //     HuyaLineModel(line: "hw.flv.huya.com", lineType: HuyaLineType.flv),
    //   ];
    // }
    //var url = getRealUrl(urlData.url);

    for (var item in urlData.bitRates) {
      // var urls = <String>[];
      // for (var line in urlData.lines) {
      //   var src = line.line;
      //   src += "/${line.streamName}";
      //   if (line.lineType == HuyaLineType.flv) {
      //     //src = src.replaceAll(".m3u8", ".flv");
      //     src += ".flv";
      //   }
      //   if (line.lineType == HuyaLineType.hls) {
      //     src += ".m3u8";
      //   }
      //   var parms = processAnticode(
      //     line.lineType == HuyaLineType.flv
      //         ? line.flvAntiCode
      //         : line.hlsAntiCode,
      //     urlData.uid,
      //     line.streamName,
      //   );
      //   src += "?$parms";
      //   if (item.bitRate > 0) {
      //     src += "&ratio=${item.bitRate}";
      //   }
      //   urls.add(src);
      // }

      qualities.add(
        LivePlayQuality(
          data: {
            "urls": urlData.lines,
            "bitRate": item.bitRate,
            "codec": resolveCodecForQuality(item.name)
          },
          quality: item.name,
        ),
      );
    }

    return Future.value(qualities);
  }

  // 每次访问播放虎牙都需要获取一次，不太合理，倾向于在客户端获取保存替换
  Future<String> getHuYaUA() async {
    if (playUserAgent != null) {
      return playUserAgent!;
    }
    try {
      var result = await HttpClient.instance.getJson(
        "https://github.iill.moe/xiaoyaocz/dart_simple_live/master/assets/play_config.json",
        queryParameters: {"ts": DateTime.now().millisecondsSinceEpoch},
      );
      playUserAgent = json.decode(result)['huya']['user_agent'];
    } catch (e) {
      CoreLog.error(e);
    }
    return playUserAgent ?? HYSDK_UA;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) async {
    var ls = <String>[];
    final fallback = <String>[];
    final codec = customCookie.isEmpty ? 264 : quality.data["codec"] ?? 264;
    for (var element in quality.data["urls"]) {
      var line = element as HuyaLineModel;
      var url = await getPlayUrl(line, quality.data["bitRate"], codec: codec);
      ls.add(url);
      if (codec == 265) {
        fallback.add(url.replaceFirst('&codec=265', '&codec=264'));
      }
    }
    // 最新UA需要额外验证，此方法暂时弃用
    // var ua = await getHuYaUA();
    return LivePlayUrl(
        urls: [...ls, ...fallback], headers: {"user-agent": HYSDK_UA});
  }

  int resolveCodecForQuality(String name) =>
      customCookie.isNotEmpty && ['HDR', '蓝光', '原画'].any(name.contains)
          ? 265
          : 264;

  Future<String> getPlayUrl(HuyaLineModel line, int bitRate,
      {int codec = 264}) async {
    var antiCode = await getCndTokenInfoEx(line.streamName);
    antiCode = buildAntiCode(line.streamName, line.presenterUid, antiCode);
    var url = '${line.line}/${line.streamName}.flv?$antiCode&codec=$codec';
    if (bitRate > 0) {
      url += "&ratio=$bitRate";
    }
    return url;
  }

  // 构造 anticode, python转写
  /// [stream] streamname [presenterUid] 用户id [antiCode] 页面anti
  ///
  /// return ture anticode
  String buildAntiCode(String stream, int presenterUid, String antiCode) {
    var mapAnti = Uri(query: antiCode).queryParametersAll;
    if (!mapAnti.containsKey("fm")) {
      return antiCode;
    }

    var ctype = mapAnti["ctype"]?.first ?? "huya_pc_exe";
    var platformId = int.tryParse(mapAnti["t"]?.first ?? "0");

    bool isWap = platformId == 103;
    var clacStartTime = DateTime.now().millisecondsSinceEpoch;

    CoreLog.i(
      "using $presenterUid | ctype-{$ctype} | platformId - {$platformId} | isWap - {$isWap} | $clacStartTime",
    );

    var seqId = presenterUid + clacStartTime;
    final secretHash =
        md5.convert(utf8.encode('$seqId|$ctype|$platformId')).toString();

    final convertUid = rotl64(presenterUid);
    final calcUid = isWap ? presenterUid : convertUid;
    final fm = Uri.decodeComponent(mapAnti['fm']!.first);
    final secretPrefix = utf8.decode(base64.decode(fm)).split('_').first;
    var wsTime = mapAnti['wsTime']!.first;
    final secretStr =
        '${secretPrefix}_${calcUid}_${stream}_${secretHash}_$wsTime';

    final wsSecret = md5.convert(utf8.encode(secretStr)).toString();

    final rnd = Random();
    final ct =
        ((int.parse(wsTime, radix: 16) + rnd.nextDouble()) * 1000).toInt();
    final uuid = (((ct % 1e10) + rnd.nextDouble()) * 1e3 % 0xffffffff)
        .toInt()
        .toString();
    final Map<String, dynamic> antiCodeRes = {
      'wsSecret': wsSecret,
      'wsTime': wsTime,
      'seqid': seqId,
      'ctype': ctype,
      'ver': '1',
      'fs': mapAnti['fs']!.first,
      'fm': Uri.encodeComponent(mapAnti['fm']!.first),
      't': platformId,
    };
    if (isWap) {
      antiCodeRes.addAll({'uid': presenterUid, 'uuid': uuid});
    } else {
      antiCodeRes['u'] = convertUid;
    }

    return antiCodeRes.entries.map((e) => '${e.key}=${e.value}').join('&');
  }

  /// return sFlvToken
  Future<String> getCndTokenInfoEx(String stream) async {
    var func = "getCdnTokenInfoEx";
    var tid = HuyaUserId();
    tid.sHuYaUA = "pc_exe&7060000&official";
    var tReq = GetCdnTokenExReq();
    tReq.tId = tid;
    tReq.sStreamName = stream;
    final cookie = customCookie;
    if (cookie.isNotEmpty) {
      final client = BaseTarsHttp('https://wup.huya.com', 'liveui',
          headers: {...requestHeaders, 'Cookie': cookie}, timeOut: 10);
      try {
        final response =
            await client.tupRequest(func, tReq, GetCdnTokenExResp());
        if (response.sFlvToken.isNotEmpty) return response.sFlvToken;
      } on CoreCancelledError {
        rethrow;
      } catch (_) {
        // 登录失效时继续使用游客接口。
      } finally {
        client.dio.close();
      }
    }
    var resp = await tupClient.tupRequest(func, tReq, GetCdnTokenExResp());
    return resp.sFlvToken;
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    var resultText = await HttpClient.instance.getJson(
      "https://www.huya.com/cache.php",
      queryParameters: {
        "m": "LiveList",
        "do": "getLiveListByPage",
        "tagAll": 0,
        "page": page,
      },
    );
    var result = json.decode(resultText);
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["datas"]) {
      final cover = _roomCoverUrl(item["screenshot"]);
      var title = item["introduction"]?.toString() ?? "";
      if (title.isEmpty) {
        title = item["roomName"]?.toString() ?? "";
      }

      var roomItem = LiveRoomItem(
        roomId: item["profileRoom"].toString(),
        title: title,
        cover: cover,
        userName: item["nick"].toString(),
        online: int.tryParse(item["totalCount"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    var hasMore = result["data"]["page"] < result["data"]["totalPage"];
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    if (customCookie.isEmpty) return _loadDetail(roomId);
    try {
      return await _loadDetail(roomId);
    } on CoreCancelledError {
      rethrow;
    } catch (_) {
      // 只为本次请求回退，避免修改其他并发直播间使用的账号。
      return HuyaSite()._loadDetail(roomId);
    }
  }

  Future<LiveRoomDetail> _loadDetail(String roomId) async {
    var roomInfo = await _getRoomInfo(roomId);
    var tLiveInfo = roomInfo["roomInfo"]["tLiveInfo"];
    var tProfileInfo = roomInfo["roomInfo"]["tProfileInfo"];
    var topSid = _asPositiveInt(roomInfo["topSid"]);
    var subSid = _asPositiveInt(roomInfo["subSid"]);

    var title = tLiveInfo["sIntroduction"]?.toString() ?? "";
    if (title.isEmpty) {
      title = tLiveInfo["sRoomName"]?.toString() ?? "";
    }
    var huyaLines = <HuyaLineModel>[];
    var huyaBiterates = <HuyaBitRateModel>[];
    //读取可用线路
    var lines = tLiveInfo["tLiveStreamInfo"]["vStreamInfo"]["value"];
    for (var item in lines) {
      if ((item["sFlvUrl"]?.toString() ?? "").isNotEmpty) {
        huyaLines.add(
          HuyaLineModel(
            line: item["sFlvUrl"].toString(),
            lineType: HuyaLineType.flv,
            flvAntiCode: item["sFlvAntiCode"].toString(),
            hlsAntiCode: item["sHlsAntiCode"].toString(),
            streamName: item["sStreamName"].toString(),
            cdnType: item["sCdnType"].toString(),
            presenterUid: topSid > 0 ? topSid : subSid,
          ),
        );
      }
    }

    //清晰度
    var biterates = tLiveInfo["tLiveStreamInfo"]["vBitRateInfo"]["value"];
    for (var item in biterates) {
      var name = item["sDisplayName"].toString();
      if (name.contains("HDR") && customCookie.isEmpty) {
        continue;
      }
      huyaBiterates.add(
        HuyaBitRateModel(bitRate: item["iBitRate"], name: name),
      );
    }

    final categoryId = _resolveHuyaCategoryId(tLiveInfo);
    final categoryName = tLiveInfo["sGameFullName"]?.toString().trim();
    final categoryParentId = _resolveHuyaParentCategoryId(tLiveInfo);
    final categoryParentName = _resolveHuyaParentCategoryName(tLiveInfo);

    return LiveRoomDetail(
      cover: tLiveInfo["sScreenshot"].toString(),
      online: tLiveInfo["lTotalCount"],
      roomId: tLiveInfo["lProfileRoom"].toString(),
      title: title,
      userName: tProfileInfo["sNick"].toString(),
      userAvatar: tProfileInfo["sAvatar180"].toString(),
      introduction: tLiveInfo["sIntroduction"].toString(),
      notice: roomInfo["welcomeText"].toString(),
      status: roomInfo["roomInfo"]["eLiveStatus"] == 2,
      data: HuyaUrlDataModel(
        presenterId: _rankPresenterId(roomInfo["roomInfo"]),
        url:
            "https:${utf8.decode(base64.decode(roomInfo["roomProfile"]["liveLineUrl"].toString()))}",
        lines: huyaLines,
        bitRates: huyaBiterates,
        uid: getUid(t: 13, e: 10),
      ),
      danmakuData: HuyaDanmakuArgs(
        ayyuid: tLiveInfo["lYyid"] ?? 0,
        topSid: topSid,
        subSid: subSid,
      ),
      url: "https://www.huya.com/$roomId",
      categoryId: categoryId,
      categoryName: categoryName?.isEmpty ?? true ? null : categoryName,
      categoryParentId: categoryParentId,
      categoryParentName: categoryParentName,
      categoryPic: _resolveHuyaCategoryPic(categoryId),
    );
  }

  Future<Map> _getRoomInfo(String roomId) async {
    var resultText = await HttpClient.instance.getText(
      "https://m.huya.com/$roomId",
      queryParameters: {},
      header: {
        "user-agent": kUserAgent,
        if (customCookie.isNotEmpty) "cookie": customCookie
      },
    );
    var text = RegExp(
      r"window\.HNF_GLOBAL_INIT.=.\{[\s\S]*?\}[\s\S]*?</script>",
      multiLine: false,
    ).firstMatch(resultText)?.group(0);
    var jsonText = text!
        .replaceAll(RegExp(r"window\.HNF_GLOBAL_INIT.=."), '')
        .replaceAll("</script>", "")
        .replaceAllMapped(RegExp(r'function.*?\(.*?\).\{[\s\S]*?\}'), (match) {
      return '""';
    });

    var jsonObj = json.decode(jsonText);
    var topSid = int.tryParse(
      RegExp(r'lChannelId":([0-9]+)').firstMatch(resultText)?.group(1) ?? "0",
    );
    var subSid = int.tryParse(
      RegExp(r'lSubChannelId":([0-9]+)').firstMatch(resultText)?.group(1) ??
          "0",
    );
    topSid = topSid != null && topSid > 0
        ? topSid
        : _firstPositiveIntByKeys(jsonObj, const {"lchannelid", "channelid"});
    subSid = subSid != null && subSid > 0
        ? subSid
        : _firstPositiveIntByKeys(jsonObj, const {
            "lsubchannelid",
            "subchannelid",
          });
    jsonObj["topSid"] = topSid;
    jsonObj["subSid"] = subSid;
    return jsonObj;
  }

  int _asPositiveInt(dynamic value) {
    if (value is int) {
      return value > 0 ? value : 0;
    }
    final parsed = int.tryParse(value?.toString().trim() ?? "");
    return parsed != null && parsed > 0 ? parsed : 0;
  }

  int _firstPositiveIntByKeys(
    dynamic source,
    Set<String> keys, {
    int depth = 0,
  }) {
    if (source == null || depth > 8) {
      return 0;
    }
    if (source is Map) {
      for (final entry in source.entries) {
        final key = entry.key?.toString().toLowerCase();
        if (key != null && keys.contains(key)) {
          final value = _asPositiveInt(entry.value);
          if (value > 0) {
            return value;
          }
        }
      }
      for (final value in source.values) {
        final result = _firstPositiveIntByKeys(value, keys, depth: depth + 1);
        if (result > 0) {
          return result;
        }
      }
    } else if (source is List) {
      for (final item in source) {
        final result = _firstPositiveIntByKeys(item, keys, depth: depth + 1);
        if (result > 0) {
          return result;
        }
      }
    }
    return 0;
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    var resultText = await HttpClient.instance.getJson(
      "https://search.cdn.huya.com/",
      queryParameters: {
        "m": "Search",
        "do": "getSearchContent",
        "q": keyword,
        "uid": 0,
        "v": 4,
        "typ": -5,
        "livestate": 0,
        "rows": _huyaSearchPageSize,
        "start": (page - 1) * _huyaSearchPageSize,
      },
      cancellation: cancellation,
    );
    final searchResult = _parseHuyaSearchResult(
      resultText,
      "3",
      "rooms",
      page,
    );
    var items = <LiveRoomItem>[];
    for (final item in searchResult.docs) {
      final roomId = item["room_id"]?.toString().trim() ?? "";
      if (roomId.isEmpty || roomId == "null") {
        throw _invalidHuyaSearchResponse("rooms");
      }
      final cover = _roomCoverUrl(item["game_screenshot"]);

      var title = item["game_introduction"]?.toString() ?? "";
      if (title.isEmpty) {
        title = item["game_roomName"]?.toString() ?? "";
      }

      var roomItem = LiveRoomItem(
        roomId: roomId,
        title: title,
        cover: cover,
        userName: item["game_nick"]?.toString() ?? "",
        online: int.tryParse(item["game_total_count"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveSearchRoomResult(
      hasMore: searchResult.continuation == SearchContinuation.more,
      items: items,
      metadata: _buildHuyaSearchMetadata(searchResult),
    );
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    var resultText = await HttpClient.instance.getJson(
      "https://search.cdn.huya.com/",
      queryParameters: {
        "m": "Search",
        "do": "getSearchContent",
        "q": keyword,
        "uid": 0,
        "v": 1,
        "typ": -5,
        "livestate": 0,
        "rows": _huyaSearchPageSize,
        "start": (page - 1) * _huyaSearchPageSize,
      },
      cancellation: cancellation,
    );
    final searchResult = _parseHuyaSearchResult(
      resultText,
      "1",
      "anchors",
      page,
    );
    var items = <LiveAnchorItem>[];
    for (final item in searchResult.docs) {
      final roomId = item["room_id"]?.toString().trim() ?? "";
      if (roomId.isEmpty || roomId == "null") {
        throw _invalidHuyaSearchResponse("anchors");
      }
      var anchorItem = LiveAnchorItem(
        roomId: roomId,
        avatar: item["game_avatarUrl180"]?.toString() ?? "",
        userName: item["game_nick"]?.toString() ?? "",
        liveStatus:
            item["gameLiveOn"] == true || item["gameLiveOn"] == 1,
      );
      items.add(anchorItem);
    }
    return LiveSearchAnchorResult(
      hasMore: searchResult.continuation == SearchContinuation.more,
      items: items,
      metadata: _buildHuyaSearchMetadata(searchResult),
    );
  }

  LiveSearchMetadata _buildHuyaSearchMetadata(
    _HuyaSearchResult result,
  ) {
    return LiveSearchMetadata(
      continuation: result.continuation,
      origin: SearchOrigin.native,
    );
  }

  _HuyaSearchResult _parseHuyaSearchResult(
    dynamic payload,
    String responseKey,
    String searchType,
    int page,
  ) {
    dynamic decoded = payload;
    if (payload is String) {
      try {
        decoded = json.decode(payload);
      } on FormatException {
        throw _invalidHuyaSearchResponse(searchType);
      }
    }
    if (decoded is! Map) {
      throw _invalidHuyaSearchResponse(searchType);
    }

    final response = decoded["response"];
    if (response is! Map) {
      throw _invalidHuyaSearchResponse(searchType);
    }
    final section = response[responseKey];
    if (section is! Map) {
      throw _invalidHuyaSearchResponse(searchType);
    }
    final docs = section["docs"];
    final total = _parseHuyaSearchTotal(section["numFound"]);
    if (docs is! List || total == null) {
      throw _invalidHuyaSearchResponse(searchType);
    }

    final parsedDocs = <Map<dynamic, dynamic>>[];
    final seenRoomIds = <String>{};
    for (final doc in docs) {
      if (doc is! Map) {
        throw _invalidHuyaSearchResponse(searchType);
      }
      final roomId = doc["room_id"]?.toString().trim() ?? "";
      if (roomId.isNotEmpty && !seenRoomIds.add(roomId)) {
        continue;
      }
      parsedDocs.add(doc);
    }
    return _HuyaSearchResult(
      docs: parsedDocs,
      total: total,
      continuation: total > page * _huyaSearchPageSize
          ? SearchContinuation.more
          : SearchContinuation.done,
    );
  }

  int? _parseHuyaSearchTotal(dynamic value) {
    if (value is int) {
      return value >= 0 ? value : null;
    }
    final parsed = int.tryParse(value?.toString() ?? "");
    return parsed != null && parsed >= 0 ? parsed : null;
  }

  CoreError _invalidHuyaSearchResponse(String searchType) {
    return CoreError(
      "Huya $searchType search response has an invalid structure",
      kind: CoreErrorKind.response,
    );
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var roomInfo = await _getRoomInfo(roomId);
    return roomInfo["roomInfo"]["eLiveStatus"] == 2;
  }

  /// 匿名登录获取uid
  Future<String> getAnonymousUid() async {
    var result = await HttpClient.instance.postJson(
      "https://udblgn.huya.com/web/anonymousLogin",
      data: {
        "appId": 5002,
        "byPass": 3,
        "context": "",
        "version": "2.4",
        "data": {},
      },
      header: {"user-agent": kUserAgent},
    );
    return result["data"]["uid"].toString();
  }

  int rotl64(int t) {
    final low = t & 0xFFFFFFFF;
    final rotatedLow = ((low << 8) | (low >> 24)) & 0xFFFFFFFF;
    final high = t & ~0xFFFFFFFF;
    return high | rotatedLow;
  }

  String getUUid() {
    var currentTime = DateTime.now().millisecondsSinceEpoch;
    var randomValue = Random().nextInt(4294967295);
    var result = (currentTime % 10000000000 * 1000 + randomValue) % 4294967295;
    return result.toString();
  }

  String getUid({int? t, int? e}) {
    var n = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
        .split("");
    var o = List.filled(36, '');
    if (t != null) {
      for (var i = 0; i < t; i++) {
        o[i] = n[Random().nextInt(e ?? n.length)];
      }
    } else {
      o[8] = o[13] = o[18] = o[23] = "-";
      o[14] = "4";
      for (var i = 0; i < 36; i++) {
        if (o[i].isEmpty) {
          var r = Random().nextInt(16);
          o[i] = n[19 == i ? 3 & r | 8 : r];
        }
      }
    }
    return o.join("");
  }

  // String getRealUrl(String e) {
  //   //https://github.com/wbt5/real-url/blob/master/huya.py
  //   //使用ChatGPT转换的Dart代码,ChatGPT真好用
  //   List<String> iAndB = e.split('?');
  //   String i = iAndB[0];
  //   String b = iAndB[1];
  //   List<String> r = i.split('/');
  //   String s = r[r.length - 1].replaceAll(RegExp(r'.(flv|m3u8)'), '');
  //   List<String> bs = b.split('&');
  //   List<String> c = [];
  //   c.addAll(bs.take(3));
  //   c.add(bs.skip(3).join("&"));
  //   Map<String, String> n = {};
  //   for (var str in c) {
  //     List<String> keyValue = str.split('=');
  //     n[keyValue[0]] = keyValue[1];
  //   }
  //   String fm = Uri.decodeFull(n['fm'] ?? "").split("&")[0];
  //   String u = utf8.decode(base64Decode(fm));
  //   String p = u.split('_')[0];
  //   String f = (DateTime.now().millisecondsSinceEpoch * 1000).toString();
  //   String l = n['wsTime'] ?? "";
  //   String t = '0';
  //   String h = [p, t, s, f, l].join("_");
  //   String m = md5.convert(utf8.encode(h)).toString();
  //   String y = c[c.length - 1];
  //   String url = "$i?wsSecret=$m&wsTime=$l&u=$t&seqid=$f&$y";
  //   url = url.replaceAll("&ctype=tars_mobile", "");
  //   url = url.replaceAll(RegExp(r"ratio=\d+&"), "");
  //   url = url.replaceAll(RegExp(r"imgplus_\d+"), "imgplus");
  //   return url;
  // }

  String processAnticode(String anticode, String uid, String streamname) {
    // 来源：https://github.com/iceking2nd/real-url/blob/master/huya.py
    // https://github.com/SeaHOH/ykdl/blob/master/ykdl/extractors/huya/live.py
    // 通过ChatGPT转换的Dart代码
    var query = Uri.splitQueryString(anticode);

    query["t"] = "103";
    query["ctype"] = "tars_mobile";

    final wsTime = (DateTime.now().millisecondsSinceEpoch ~/ 1000 + 21600)
        .toRadixString(16);
    final seqId =
        (DateTime.now().millisecondsSinceEpoch + int.parse(uid)).toString();

    final fm = utf8.decode(base64.decode(Uri.decodeComponent(query['fm']!)));
    final wsSecretPrefix = fm.split('_').first;
    final wsSecretHash = md5
        .convert(utf8.encode('$seqId|${query["ctype"]}|${query["t"]}'))
        .toString();
    final wsSecret = md5
        .convert(
          utf8.encode(
            '${wsSecretPrefix}_${uid}_${streamname}_${wsSecretHash}_$wsTime',
          ),
        )
        .toString();

    return Uri(
      queryParameters: {
        "wsSecret": wsSecret,
        "wsTime": wsTime,
        "seqid": seqId,
        "ctype": query["ctype"]!,
        "ver": "1",
        "fs": query["fs"]!,
        // "sphdcdn": query["sphdcdn"] ?? "",
        // "sphdDC": query["sphdDC"] ?? "",
        // "sphd": query["sphd"] ?? "",
        // "exsphd": query["exsphd"] ?? "",
        "dMod": "mseh-0",
        "sdkPcdn": "1_1",
        "uid": uid,
        "uuid": getUUid(),
        "t": query["t"]!,
        "sv": "202411221719",
        "sdk_sid": "1732862566708",
        "a_block": "0",
      },
    ).query;
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({
    required String roomId,
    LiveRoomDetail? detail,
  }) async {
    //尚不支持
    final pidCandidates = <int>{};
    final danmakuArgs = detail?.danmakuData is HuyaDanmakuArgs
        ? detail!.danmakuData as HuyaDanmakuArgs
        : null;
    if (danmakuArgs != null) {
      if (danmakuArgs.topSid > 0) {
        pidCandidates.add(danmakuArgs.topSid);
      }
      if (danmakuArgs.subSid > 0) {
        pidCandidates.add(danmakuArgs.subSid);
      }
    }
    if (detail?.data is HuyaUrlDataModel) {
      final data = detail!.data as HuyaUrlDataModel;
      for (final line in data.lines) {
        if (line.presenterUid > 0) {
          pidCandidates.add(line.presenterUid);
        }
      }
    }

    final profileRoomId = int.tryParse(roomId) ?? 0;
    if (profileRoomId > 0) {
      pidCandidates.add(profileRoomId);
    }

    if (pidCandidates.isEmpty ||
        (pidCandidates.length == 1 && pidCandidates.contains(profileRoomId))) {
      final roomInfo = await _getRoomInfo(roomId);
      final topSid = roomInfo["topSid"];
      final subSid = roomInfo["subSid"];
      if (topSid is int && topSid > 0) {
        pidCandidates.add(topSid);
      }
      if (subSid is int && subSid > 0) {
        pidCandidates.add(subSid);
      }
    }

    if (pidCandidates.isEmpty) {
      _logHeadlineEmpty(roomId, pidCandidates, "no pid candidate");
      return [];
    }

    for (final pid in pidCandidates) {
      if (pid <= 0) {
        continue;
      }
      try {
        final messages = await _fetchHeadLineMessages(pid);
        if (messages.isNotEmpty) {
          return messages;
        }
      } catch (e) {
        CoreLog.error("Huya headline fetch failed for pid=$pid: $e");
      }
    }
    _logHeadlineEmpty(roomId, pidCandidates, "empty response");
    return [];
  }

  void _logHeadlineEmpty(String roomId, Set<int> pidCandidates, String reason) {
    final now = DateTime.now();
    final last = _lastHeadlineEmptyLogAt;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    _lastHeadlineEmptyLogAt = now;
    CoreLog.d(
      "Huya headline $reason, roomId=$roomId, pidCandidates=${pidCandidates.join(",")}",
    );
  }

  // 互动榜使用主播 UID，房间号和 YY 号都不能代替它。
  int _rankPresenterId(Map room) {
    final uid = _asPositiveInt(room["tProfileInfo"]?["lUid"]);
    return uid > 0 ? uid : _asPositiveInt(room["tLiveInfo"]?["lUid"]);
  }

  @override
  Future<List<LiveContributionRankItem>> getContributionRank({
    required String roomId,
    LiveRoomDetail? detail,
    HuyaRankType type = HuyaRankType.interaction,
  }) async {
    final data = detail?.data;
    var pid = data is HuyaUrlDataModel ? data.presenterId : 0;
    if (pid <= 0) {
      final info = await _getRoomInfo(roomId);
      pid = _rankPresenterId(info["roomInfo"]);
    }
    if (pid <= 0) throw CoreError("未获取到虎牙主播 ID，请刷新直播间");

    final client =
        type == HuyaRankType.superFans || type == HuyaRankType.guardian
            ? _extraRankClient
            : _rankClient;
    final response = await client.tupRequest(
      type.method,
      HuyaRankRequest(pid, type),
      HuyaRankResponse(type),
    );
    final list = response.list;
    final unescape = HtmlUnescape();
    return list.entries.asMap().entries.map((entry) {
      final item = entry.value;
      final name = unescape.convert(item.nickname).trim();
      final avatar = item.avatar.trim();
      return LiveContributionRankItem(
        rank: item.rank > 0 ? item.rank : entry.key + 1,
        userName: name.isEmpty ? "匿名用户" : name,
        avatar: avatar.startsWith("//") ? "https:$avatar" : avatar,
        scoreText: list.scoreText(item),
        fansLevel: item.badgeLevel > 0 ? item.badgeLevel : null,
        fansName: list.badgeName.isEmpty ? null : list.badgeName,
        userLevel: item.level > 0 ? item.level : null,
        userLevelText: item.level > 0 ? "Lv.${item.level}" : null,
      );
    }).toList();
  }

  Future<List<LiveSuperChatMessage>> _fetchHeadLineMessages(int pid) async {
    final userId = HuyaUserId()..sHuYaUA = HYSDK_UA;
    final req = GetGameEventMessageBoardReq()
      ..lPid = pid
      ..tId = userId
      ..iMessageBoardScope = 0
      ..iPageSize = 10;
    final rsp = await messageBoardClient.tupRequest(
      "getHeadLineMessageBoard",
      req,
      GetGameEventMessageBoardRsp(),
    );

    final now = DateTime.now();
    return rsp.tMessageBoardPanel.vGameEventMessageBoardInfo
        .map((item) {
          final content = item.sContent.trim();
          if (content.isEmpty) {
            return null;
          }

          final remainingSeconds =
              item.iCountDown > 0 ? item.iCountDown : item.iTotalSec;
          if (remainingSeconds <= 0) {
            return null;
          }

          final totalSeconds =
              item.iTotalSec > 0 ? item.iTotalSec : remainingSeconds;
          final price = item.iCost > 0
              ? item.iCost
              : item.iCostPay > 0
                  ? max(1, (item.iCostPay / 100).round())
                  : 0;
          final endTime = now.add(Duration(seconds: max(1, remainingSeconds)));
          final startTime = endTime.subtract(
            Duration(seconds: max(1, totalSeconds)),
          );
          return LiveSuperChatMessage(
            id: item.lMessageId > 0 ? item.lMessageId.toString() : null,
            backgroundBottomColor: "#F97316",
            backgroundColor: "#FED7AA",
            endTime: endTime,
            face: item.tMessageUser.sAvatar,
            message: content,
            price: price,
            startTime: startTime,
            userName: item.tMessageUser.sNick.trim(),
          );
        })
        .whereType<LiveSuperChatMessage>()
        .toList();
  }
}

class _HuyaSearchResult {
  final List<Map<dynamic, dynamic>> docs;
  final int total;
  final SearchContinuation continuation;

  const _HuyaSearchResult({
    required this.docs,
    required this.total,
    required this.continuation,
  });
}

class HuyaUrlDataModel {
  final int presenterId;
  final String url;
  final String uid;
  List<HuyaLineModel> lines;
  List<HuyaBitRateModel> bitRates;

  HuyaUrlDataModel({
    this.presenterId = 0,
    required this.bitRates,
    required this.lines,
    required this.url,
    required this.uid,
  });

  @override
  String toString() {
    return json.encode({
      "url": url,
      "uid": uid,
      "lines": lines.map((e) => e.toString()).toList(),
      "bitRates": bitRates.map((e) => e.toString()).toList(),
    });
  }
}

enum HuyaLineType { flv, hls }

class HuyaLineModel {
  final String line;
  final String cdnType;
  final String flvAntiCode;
  final String hlsAntiCode;
  final String streamName;
  final HuyaLineType lineType;
  int bitRate;
  final int presenterUid; // topSid = subSid = presenterUid

  HuyaLineModel({
    required this.line,
    required this.lineType,
    required this.flvAntiCode,
    required this.hlsAntiCode,
    required this.streamName,
    required this.cdnType,
    this.bitRate = 0,
    required this.presenterUid,
  });

  @override
  String toString() {
    return json.encode({
      "line": line,
      "cdnType": cdnType,
      "flvAntiCode": flvAntiCode,
      "hlsAntiCode": hlsAntiCode,
      "streamName": streamName,
      "lineType": lineType.toString(),
      "presenterUid": presenterUid,
    });
  }
}

class HuyaBitRateModel {
  final String name;
  final int bitRate;

  HuyaBitRateModel({required this.bitRate, required this.name});

  @override
  String toString() {
    return json.encode({"name": name, "bitRate": bitRate});
  }
}
