import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/web_socket_util.dart';
import 'package:simple_live_core/src/danmaku/douyu_emoji_assets.dart';

import '../common/binary_writer.dart';

class DouyuDanmaku implements LiveDanmaku {
  @override
  int heartbeatTime = 45 * 1000;

  /// 弹幕文本中的斗鱼表情片段（优先斗鱼原版映射，回退通用 Twemoji）。
  List<LiveMessageSpan> _emojiSpans(String content) =>
      buildDouyuEmojiSpans(content);

  List<String>? _emojiImageUrls(String content) {
    final urls = buildDouyuEmojiSpans(content)
        .where((s) => s.isImage)
        .map((s) => s.imageUrl!.trim())
        .toSet()
        .toList();
    return urls.isEmpty ? null : urls;
  }

  @override
  Function(LiveMessage msg)? onMessage;
  @override
  Function(String msg)? onClose;
  @override
  Function()? onReady;
  @override
  Function(String msg)? onNotice;

  /// 弹幕服务器端口，按当前可用性排序。
  ///
  /// 斗鱼的 8501–8506 六个端口并非同时在线：目前多数网络下 8501、8502 会拒绝
  /// 连接，8503–8506 正常。主地址原先写死 8501，每次进入房间都要先把不可用的
  /// 端口试一遍，既拖慢首屏又把失败原文显示到界面上。这里把当前可用的端口排在
  /// 前面，不可用的仍保留在队尾——它们随时可能重新开放，不能直接删。
  static const List<int> kServerPorts = [8503, 8504, 8505, 8506, 8501, 8502];

  /// 本进程内上一次真正连上的端口；没有则用 [kServerPorts] 首位。
  static int? _lastWorkingPort;

  String get serverUrl =>
      "wss://danmuproxy.douyu.com:${_lastWorkingPort ?? kServerPorts.first}";

  static List<String> get serverUrls => List<String>.unmodifiable(
        kServerPorts.map((port) => "wss://danmuproxy.douyu.com:$port"),
      );

  WebScoketUtils? webScoketUtils;

  /// 本次实例是否成功连上过。没连上过之前的失败属于候选地址轮询细节，
  /// 不该以"与服务器断开连接"的名义出现在弹幕流里。
  bool _everConnected = false;

  /// 进房确认超时。
  ///
  /// 服务端在不同发送组合下的行为：
  /// - `loginreq` + `joingroup` 都发出：`loginres`、`uenter`、`chatmsg` 正常下发
  /// - 只发 `loginreq`（漏掉 `joingroup`）：`loginres` 照常、连接一直保持，
  ///   但 `chatmsg`/`uenter` 为零，且永远不会自行恢复
  /// - 只发 `joingroup`：连 `loginres` 都没有
  ///
  /// 第二种情况就是"提示连接成功但弹幕不加载"的来源：握手、登录、心跳全部
  /// 正常，唯一的区别是房间没有订阅上。它在界面上与"这个房间没人说话"无法
  /// 区分，所以连接成功之后还要再确认是否收到过房间内容。
  ///
  /// 服务端正常时 `loginres` 在握手后 1 秒内就会到达，8 秒足以判定没有进房。
  static const Duration kJoinAckTimeout = Duration(seconds: 8);

  /// 漏发或丢包时，最多在原连接上补发几次进入请求。
  /// 补发比重建连接代价小，丢的通常也只是 joingroup 这一条订阅包。
  static const int kMaxJoinAttempts = 3;

  /// 订阅成功后迟迟没有弹幕/进场消息的等待时间。即使房间完全静默，服务端也会
  /// 把自己发出的 `mrkl` 心跳回显回来（约每 45 秒一条），这段时间足以确认链路是
  /// 活的、只是这个房间没有弹幕 —— 到点给界面一句说明，避免被误认为故障。
  static const Duration kQuietRoomHintTimeout = Duration(seconds: 90);

  /// 只承载链路自身状态、或明确表示出错的报文类型，都不能当作"房间有内容"的证据。
  /// 只发 `loginreq` 也会收到 `loginres` 与 `pingreq`，所以确认进房成功
  /// 要看有没有这几类以外的报文。
  ///
  /// `err`/`error` 也在其中：服务端拒绝订阅时（房间不存在、被风控）就是回一条
  /// 错误包，若把它算作"房间有内容"，补发订阅会被立刻取消，界面只剩一句
  /// "连接成功"却永远没有弹幕。
  ///
  /// `mrkl` 是**自己发出去的心跳被服务端原样回显**（实测：45s 发出 mrkl 后约
  /// 130ms 就收到一条 `type@=mrkl/` 下行）。它是自己造出来的下行流量，与房间
  /// 有没有订阅上毫无关系，必须排除——否则第一条心跳一回显，补发订阅就被取消，
  /// 整条进房确认链等于每 45 秒被自己骗过去一次。
  static const List<String> kControlPacketTypes = [
    "loginres",
    "loginresp",
    "pingreq",
    "mrkl",
    "err",
    "error",
  ];

  Timer? _joinAckTimer;
  Timer? _quietHintTimer;
  int _joinAttempts = 0;
  String? _joinRoomId;
  bool _quietHintShown = false;

  /// 是否已经看到过房间内容（`loginres`/`pingreq` 之外的任意报文）。
  bool _roomTrafficSeen = false;

  /// 进入房间：登录 + 订阅，两条包都要实际发送出去。
  ///
  /// 空 body 是 `serializeDouyu` 出错时的返回值：这时订阅请求实际并没有发出，
  /// 发一条空包只会让这边误以为订阅成功。
  void joinRoom(roomId) {
    final id = roomId.toString();
    if (id.isEmpty) {
      return;
    }
    _joinRoomId = id;
    _sendJoinPackets();
    _scheduleJoinRetry();
  }

  void _sendJoinPackets() {
    final id = _joinRoomId;
    if (id == null) {
      return;
    }
    _joinAttempts += 1;
    final login = serializeDouyu("type@=loginreq/roomid@=$id/");
    final join = serializeDouyu("type@=joingroup/rid@=$id/gid@=-9999/");
    if (login.isEmpty || join.isEmpty) {
      CoreLog.w("[DouyuDanmaku] 进入房间报文序列化失败，跳过发送");
      return;
    }
    webScoketUtils?.sendMessage(login);
    webScoketUtils?.sendMessage(join);
  }

  /// 没看到任何房间内容时，过一会儿在原连接上重发一次订阅。
  ///
  /// 重发只发生在"一条房间内容都没收到"的前提下，所以正在正常收弹幕的房间
  /// 不会被重复订阅；而真正漏订阅的连接，靠这个就能自己恢复，不用退出重进。
  void _scheduleJoinRetry() {
    _joinAckTimer?.cancel();
    if (_roomTrafficSeen) {
      return;
    }
    if (_joinAttempts >= kMaxJoinAttempts) {
      // 补发用尽仍一条房间内容都看不到。这种连接有两种可能：订阅确实没生效，
      // 或者房间本身只发链路报文（录像房/无人房）——两者在协议上无法区分，
      // 所以提示要同时说清两种可能，不能一口咬定是故障。
      onNotice?.call("弹幕暂无数据（录像/无人发言房间属正常，也可能是订阅未生效，重进房间可恢复）");
      _maybeRebuildForSilence();
      return;
    }
    _joinAckTimer = Timer(kJoinAckTimeout, () {
      if (_roomTrafficSeen) {
        return;
      }
      CoreLog.w(
          "[DouyuDanmaku] 订阅后 ${kJoinAckTimeout.inSeconds}s 无任何房间内容，重发进入请求（第 ${_joinAttempts + 1} 次）");
      _sendJoinPackets();
      _scheduleJoinRetry();
    });
  }

  /// 确认收到过房间内容：`loginres`/`pingreq` 之外的任意报文都算，
  /// 同时停止补发并启动"暂无弹幕"提示。
  void _noteRoomTraffic() {
    if (_roomTrafficSeen) {
      return;
    }
    _roomTrafficSeen = true;
    _joinAckTimer?.cancel();
    _joinAckTimer = null;
    _startQuietHint();
  }

  /// 真正有弹幕/进场消息了，撤掉"暂无弹幕"的预备提示。
  void _noteDanmuSeen() {
    if (_quietHintTimer != null) {
      _quietHintTimer?.cancel();
      _quietHintTimer = null;
    }
  }

  /// 订阅成功但迟迟没有弹幕时，给界面一句明确说明。
  void _startQuietHint() {
    if (_quietHintShown) {
      return;
    }
    _quietHintTimer?.cancel();
    _quietHintTimer = Timer(kQuietRoomHintTimeout, () {
      if (_quietHintShown) {
        return;
      }
      _quietHintShown = true;
      onNotice?.call("该房间暂时没有新弹幕（录像或无人发言的房间属正常情况）");
    });
  }

  void _cancelJoinTimers() {
    _joinAckTimer?.cancel();
    _joinAckTimer = null;
    _quietHintTimer?.cancel();
    _quietHintTimer = null;
  }

  /// 补发订阅用尽后，允许重建连接的次数。
  ///
  /// 实测每次新建 WebSocket 都能在 150ms 内正常收到房间弹幕，而在**同一条连接**
  /// 上反复补发 `joingroup` 有时就是收不到接受——即服务端侧这次订阅没生效，
  /// 客户端在原连接上做什么补救都没用。所以补发用完之后要换一条连接。
  ///
  /// 必须有上限：真正没人说话的房间（录像房）也走这条路，不设上限就会无休止地
  /// 重连。2 次足够排除偶发，之后停在提示上，不再产生额外流量。
  static const int kMaxSilenceRebuilds = 2;

  int _silenceRebuilds = 0;

  /// 补发订阅仍未见效时，换一条连接重试（原因见 [kMaxSilenceRebuilds]）。
  void _maybeRebuildForSilence() {
    if (_silenceRebuilds >= kMaxSilenceRebuilds) {
      return;
    }
    _silenceRebuilds += 1;
    CoreLog.w(
        "[DouyuDanmaku] 补发订阅无效果，重建连接（第 $_silenceRebuilds/$kMaxSilenceRebuilds 次）");
    webScoketUtils?.reconnect();
  }

  /// 单测观察点：确认链的内部状态，不参与运行时逻辑。
  bool get roomTrafficSeen => _roomTrafficSeen;

  int get silenceRebuilds => _silenceRebuilds;

  int get joinAttempts => _joinAttempts;

  /// 是否还在等"房间内容"（true = 已安排补发）。
  bool get joinRetryPending => _joinAckTimer != null;

  /// 是否还在等"第一条弹幕"（true = 已安排暂无弹幕提示）。
  bool get quietHintPending => _quietHintTimer != null;

  /// 从候选地址里取出端口号。
  static int? _portOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasPort) {
      return null;
    }
    return uri.port;
  }

  @override
  Future start(dynamic args) async {
    webScoketUtils = WebScoketUtils(
      url: serverUrl,
      backupUrls: serverUrls.where((url) => url != serverUrl).toList(),
      shuffleUrls: true,
      // 六个端口全部尝试。8501–8506 通常被当作等价地址池（部分网络下并非每个
      // 都能连上），限制为 5 个等于每轮随机漏掉一个。
      maxConnectAttempts: kServerPorts.length,
      connectTimeout: const Duration(seconds: 3),
      // 握手超时必须单独设：connectTimeout 只管 TCP 建连，服务端 accept 后不回
      // WebSocket 升级响应时 ready 会永久悬挂（实测传 3s、静默等 12s 无任何回调），
      // 悬挂期间既不报错也不重连，界面就永久停在"正在连接弹幕服务器"。
      handshakeTimeout: const Duration(seconds: 6),
      // 候选地址轮询用短间隔：6 个端口里有 2 个常年被拒，若按 reconnectDelay
      // 的 5s 起步指数退避，找到可用端口最坏要等一分多钟。
      attemptRetryDelay: const Duration(milliseconds: 400),
      reconnectDelay: const Duration(seconds: 5),
      // 指数退避封顶 60s：服务器短时故障或网络抖动时不再以固定 5s 间隔反复重连。
      maxReconnectDelay: const Duration(seconds: 60),
      // 半开连接看门狗：实测服务端只在连接初期下发一条 `pingreq`，之后靠把自己
      // 发出的 `mrkl` 原样回显来维持下行（45s 发出 → 约 130ms 后收到回显）。
      // 所以正常链路最多 45 秒必有一个下行帧，120s 无任何下行即可判定链路已死。
      rxIdleTimeout: const Duration(seconds: 120),
      onRxIdle: (idle) {
        CoreLog.w("[DouyuDanmaku] ${idle.inSeconds}s 未收到任何下行数据，主动重建连接");
      },
      heartBeatTime: heartbeatTime,
      onMessage: (e) {
        decodeMessage(e);
      },
      onReady: () {
        // 记住真正可用的端口，同进程后续进房直接命中。
        final port = _portOf(webScoketUtils?.activeUrl ?? serverUrl);
        if (port != null) {
          _lastWorkingPort = port;
        }
        _everConnected = true;
        // 每条新连接都要重新确认订阅：上一次连接见过房间内容，不代表这一次
        // 的 joingroup 也被服务端接受了。
        _roomTrafficSeen = false;
        _joinAttempts = 0;
        _cancelJoinTimers();
        // `_quietHintShown` 故意不在这里重置：整场直播只提示一次"暂无弹幕"，
        // 否则每次重连都重新挂提示，同一条说明会被反复刷出来。
        onReady?.call();
        joinRoom(args);
      },
      onHeartBeat: () {
        heartbeat();
      },
      onReconnect: () {
        if (!_everConnected) {
          return;
        }
        onClose?.call("与服务器断开连接，正在尝试重连");
      },
      onConnectAttemptFailed: (e) {
        CoreLog.w("[DouyuDanmaku] 候选弹幕地址连接失败，尝试下一个：$e");
      },
      onClose: (e) {
        CoreLog.w("[DouyuDanmaku] 弹幕连接失败：$e");
        onClose?.call("服务器连接失败$e");
      },
    );
    webScoketUtils?.connect();
  }

  @override
  void heartbeat() {
    var data = serializeDouyu("type@=mrkl/");
    webScoketUtils?.sendMessage(data);
  }

  @override
  Future stop() async {
    _cancelJoinTimers();
    onMessage = null;
    onClose = null;
    onNotice = null;
    webScoketUtils?.close();
  }

  void decodeMessage(List<int> data) {
    try {
      // 一个 WS 帧里可能塞了多条报文（斗鱼在弹幕密集时会批量打包）。只解第一
      // 条会造成弹幕大量丢失、数量随时段忽多忽少，所以需要解出帧内全部报文。
      for (final result in deserializeDouyuAll(data)) {
        handlePacket(result);
      }
    } catch (e) {
      CoreLog.error(e);
    }
  }

  /// 处理单条已解包的 STT 文本。
  void handlePacket(String result) {
    try {
      var jsonData = sttToJObject(result);
      // STT 里出现 `//` 时 sttToJObject 会返回一组子对象，需要分别处理。
      if (jsonData is List) {
        for (final item in jsonData) {
          if (item is Map) {
            handleJson(item);
          }
        }
        return;
      }
      if (jsonData is! Map) {
        return;
      }
      handleJson(jsonData);
    } catch (e) {
      CoreLog.error(e);
    }
  }

  /// 处理一条已解析成键值对的报文。
  void handleJson(Map jsonData) {
    var type = jsonData["type"]?.toString();

    // 只要收到一条不属于链路控制的报文，就说明这个房间确实订阅上了，
    // 进房确认到此结束（原因见 kControlPacketTypes 说明）。
    if (type != null && !kControlPacketTypes.contains(type)) {
      _noteRoomTraffic();
    }

    //斗鱼好像不会返回人气值
    if (type == "chatmsg") {
      // 只丢弃正文为空的包，其余一律展示。
      //
      // 这里原本还要求 `dms` 字段存在（旧注释称用于屏蔽异常弹幕）。斗鱼开放
      // 平台文档的 chatmsg 字段表中没有 `dms` 字段，浏览器端匿名客户端也不做
      // 这个判断；该字段是否下发随时段与账号状态而变，一旦服务端不下发，
      // 真实弹幕就会被整条静默丢弃，表现为弹幕数量随时段忽多忽少。
      var txt = jsonData["txt"]?.toString() ?? "";
      if (txt.trim().isEmpty) {
        return;
      }
      var col = int.tryParse(jsonData["col"].toString()) ?? 0;
      var liveMsg = LiveMessage(
        type: LiveMessageType.chat,
        userName: jsonData["nn"].toString(),
        message: txt,
        color: getColor(col),
        imageUrls: _emojiImageUrls(txt),
        spans: _emojiSpans(txt),
      );

      onMessage?.call(liveMsg);
      // 有真实弹幕了，"暂无弹幕"的预备提示就没必要再出现。
      _noteDanmuSeen();
      return;
    }

    // 登录/错误包只记日志：不处理就没法区分"登录失败"和"登录成功但零弹幕"，
    // 而这两种情况在界面上长得一模一样。
    if (type == "loginres" || type == "loginresp") {
      CoreLog.i("[DouyuDanmaku] 登录响应 status=${jsonData["status"]}");
    } else if (type == "err" || type == "error") {
      CoreLog.w("[DouyuDanmaku] 服务端错误包 type=$type");
    }
  }

  List<int> serializeDouyu(String body) {
    try {
      const int clientSendToServer = 689;
      const int encrypted = 0;
      const int reserved = 0;

      List<int> buffer = utf8.encode(body);

      var writer = BinaryWriter([]);
      writer.writeInt(4 + 4 + body.length + 1, 4, endian: Endian.little);
      writer.writeInt(4 + 4 + body.length + 1, 4, endian: Endian.little);
      writer.writeInt(clientSendToServer, 2, endian: Endian.little);
      writer.writeInt(encrypted, 1, endian: Endian.little);
      writer.writeInt(reserved, 1, endian: Endian.little);
      writer.writeBytes(buffer);
      writer.writeInt(0, 1, endian: Endian.little);
      return writer.buffer;
    } catch (e) {
      CoreLog.error(e);
      return [];
    }
  }

  /// 解出一个 WS 帧里的全部 STT 报文。
  ///
  /// 报文格式：`[4B 总长][4B 总长][2B packType][1B 加密][1B 保留][正文][1B 0]`，
  /// 其中「总长」= 12 + 正文长 + 1 - 4 = 正文长 + 9（这是斗鱼的历史包袱，它数的
  /// 是去掉第一个长度字段之后的长度）。所以正文长 = 总长 - 9，整条记录占
  /// 12 + 正文长 + 1 = 总长 + 4 字节。
  ///
  /// 原实现只解出第一条就返回，密集房间被批量打包的帧会丢掉其余弹幕。
  /// 这里按记录依次解析，遇到长度越界或结尾字节不是 0 就停止，不猜测剩余内容。
  List<String> deserializeDouyuAll(List<int> buffer) {
    final result = <String>[];
    try {
      final bytes = Uint8List.fromList(buffer);
      final reader = BinaryReader(bytes);
      const headerLen = 12; // 4+4+2+1+1
      var offset = 0;
      // 循环上限：防御服务端异常数据导致的忙转。
      for (var guard = 0; guard < 512; guard++) {
        if (offset + headerLen + 1 > bytes.length) {
          break;
        }
        final fullMsgLength =
            reader.readInt32(endian: Endian.little); // 正文长 + 9
        reader.readInt32(endian: Endian.little); // 与第一个相同
        final bodyLength = fullMsgLength - 9;
        if (bodyLength < 0 ||
            offset + headerLen + bodyLength + 1 > bytes.length) {
          // 数据不自洽：剩下的没法信，只能丢弃。
          break;
        }
        reader.readShort(endian: Endian.little); //packType
        reader.readByte(endian: Endian.little); //encrypted
        reader.readByte(endian: Endian.little); //reserved

        final body = reader.readBytes(bodyLength);
        final terminator = reader.readByte(endian: Endian.little); //固定为0
        if (terminator != 0) {
          // 帧对齐已经不对，后面的内容不可信。
          break;
        }
        offset += headerLen + bodyLength + 1;
        result.add(utf8.decode(body, allowMalformed: true));
      }
      return result;
    } catch (e) {
      CoreLog.error(e);
      return result;
    }
  }

  //辣鸡STT
  dynamic sttToJObject(String str) {
    if (str.contains("//")) {
      var result = [];
      for (var field in str.split("//")) {
        if (field.isEmpty) {
          continue;
        }
        result.add(sttToJObject(field));
      }
      return result;
    }
    if (str.contains("@=")) {
      var result = {};
      for (var field in str.split('/')) {
        if (field.isEmpty) {
          continue;
        }
        var tokens = field.split("@=");
        var k = tokens[0];
        var v = unscapeSlashAt(tokens[1]);
        result[k] = sttToJObject(v);
      }
      return result;
    } else if (str.contains("@A=")) {
      return sttToJObject(unscapeSlashAt(str));
    } else {
      return unscapeSlashAt(str);
    }
  }

  String unscapeSlashAt(String str) {
    return str.replaceAll("@S", "/").replaceAll("@A", "@");
  }

  LiveMessageColor getColor(int type) {
    switch (type) {
      case 1:
        return LiveMessageColor(255, 0, 0);
      case 2:
        return LiveMessageColor(30, 135, 240);
      case 3:
        return LiveMessageColor(122, 200, 75);
      case 4:
        return LiveMessageColor(255, 127, 0);
      case 5:
        return LiveMessageColor(155, 57, 244);
      case 6:
        return LiveMessageColor(255, 105, 180);
      default:
        return LiveMessageColor.white;
    }
  }
}
