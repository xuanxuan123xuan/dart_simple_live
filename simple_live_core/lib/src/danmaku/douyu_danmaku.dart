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
  String serverUrl = "wss://danmuproxy.douyu.com:8501";

  static List<String> get serverUrls => List<String>.generate(
        6,
        (index) => "wss://danmuproxy.douyu.com:${8501 + index}",
      );

  WebScoketUtils? webScoketUtils;

  @override
  Future start(dynamic args) async {
    webScoketUtils = WebScoketUtils(
      url: serverUrl,
      backupUrls: serverUrls.where((url) => url != serverUrl).toList(),
      shuffleUrls: true,
      maxConnectAttempts: 5,
      connectTimeout: const Duration(seconds: 3),
      reconnectDelay: const Duration(seconds: 5),
      heartBeatTime: heartbeatTime,
      onMessage: (e) {
        return decodeMessage(e);
      },
      onReady: () {
        onReady?.call();
        joinRoom(args);
      },
      onHeartBeat: () {
        heartbeat();
      },
      onReconnect: () {
        onClose?.call("与服务器断开连接，正在尝试重连");
      },
      onClose: (e) {
        CoreLog.w("[DouyuDanmaku] 弹幕连接失败：$e");
        onClose?.call("服务器连接失败$e");
      },
    );
    webScoketUtils?.connect();
  }

  void joinRoom(roomId) {
    webScoketUtils?.sendMessage(
      serializeDouyu("type@=loginreq/roomid@=$roomId/"),
    );
    webScoketUtils?.sendMessage(
      serializeDouyu("type@=joingroup/rid@=$roomId/gid@=-9999/"),
    );
  }

  @override
  void heartbeat() {
    var data = serializeDouyu("type@=mrkl/");
    webScoketUtils?.sendMessage(data);
  }

  @override
  Future stop() async {
    onMessage = null;
    onClose = null;
    webScoketUtils?.close();
  }

  bool decodeMessage(List<int> data) {
    // One WebSocket message may contain several length-prefixed packets.
    // Control packets can precede chat messages in the same batch.
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    final header = ByteData.sublistView(bytes);
    var offset = 0;
    var accepted = false;
    while (offset + 13 <= bytes.length) {
      final length = header.getUint32(offset, Endian.little);
      final end = offset + 4 + length;
      if (length < 9 || end > bytes.length) break;
      if (_decodePacket(Uint8List.sublistView(bytes, offset, end))) {
        accepted = true;
      }
      offset = end;
    }
    return accepted;
  }

  bool _decodePacket(Uint8List data) {
    try {
      String? result = deserializeDouyu(data);
      if (result == null) {
        return false;
      }
      var jsonData = sttToJObject(result);
      if (jsonData is! Map) {
        return false;
      }

      var type = jsonData["type"]?.toString();
      final isBusinessMessage =
          const {"chatmsg", "uenter", "dgb"}.contains(type);
      if (!isBusinessMessage) {
        return false;
      }
      //斗鱼好像不会返回人气值
      if (type == "chatmsg") {
        // 屏蔽阴间弹幕
        if (jsonData["dms"] == null) {
          return true;
        }
        var col = int.tryParse(jsonData["col"].toString()) ?? 0;
        var liveMsg = LiveMessage(
          type: LiveMessageType.chat,
          userName: jsonData["nn"].toString(),
          message: jsonData["txt"].toString(),
          color: getColor(col),
          imageUrls: _emojiImageUrls(jsonData["txt"].toString()),
          spans: _emojiSpans(jsonData["txt"].toString()),
        );

        onMessage?.call(liveMsg);
      }
      return true;
    } catch (e) {
      CoreLog.error(e);
      return false;
    }
  }

  List<int> serializeDouyu(String body) {
    try {
      const int clientSendToServer = 689;
      const int encrypted = 0;
      const int reserved = 0;

      List<int> buffer = utf8.encode(body);

      var writer = BinaryWriter([]);
      writer.writeInt(4 + 4 + buffer.length + 1, 4, endian: Endian.little);
      writer.writeInt(4 + 4 + buffer.length + 1, 4, endian: Endian.little);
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

  String? deserializeDouyu(List<int> buffer) {
    try {
      var reader = BinaryReader(Uint8List.fromList(buffer));
      int fullMsgLength =
          reader.readInt32(endian: Endian.little); //fullMsgLength
      reader.readInt32(endian: Endian.little); //fullMsgLength2
      int bodyLength = fullMsgLength - 9;
      reader.readShort(endian: Endian.little); //packType
      reader.readByte(endian: Endian.little); //encrypted
      reader.readByte(endian: Endian.little); //reserved

      var bytes = reader.readBytes(bodyLength);

      reader.readByte(endian: Endian.little); //固定为0
      return utf8.decode(bytes);
    } catch (e) {
      CoreLog.error(e);
      return null;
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
