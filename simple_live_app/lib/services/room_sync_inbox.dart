import 'dart:async';
import 'dart:convert';

import 'package:simple_live_app/models/sync_account_type.dart';

class RoomSyncPayload {
  final String senderId;
  final String batchId;
  final bool overlay;
  final String content;
  final String accountType;
  final int chunkIndex;
  final int chunkTotal;
  final int itemStart;
  final int itemEnd;
  final int itemTotal;

  const RoomSyncPayload({
    this.senderId = '',
    this.batchId = '',
    required this.overlay,
    required this.content,
    this.accountType = "",
    this.chunkIndex = 1,
    this.chunkTotal = 1,
    this.itemStart = 0,
    this.itemEnd = 0,
    this.itemTotal = 0,
  });

  factory RoomSyncPayload.fromMap(Map<String, dynamic> payload) {
    var accountType = payload["accountType"]?.toString().toLowerCase() ?? "";
    if (accountType.isEmpty) {
      final content = payload["content"];
      if (content is String) {
        try {
          final decoded = jsonDecode(content);
          if (decoded is Map) {
            accountType =
                decoded["accountType"]?.toString().toLowerCase() ?? "";
          }
        } catch (_) {}
      }
    }
    return RoomSyncPayload(
      senderId: payload['senderId']?.toString() ?? '',
      batchId: payload['batchId']?.toString() ?? '',
      overlay: payload["overlay"] == true,
      content: payload["content"]?.toString() ?? "",
      accountType: accountType,
      chunkIndex: _readInt(payload["chunkIndex"], fallback: 1),
      chunkTotal: _readInt(payload["chunkTotal"], fallback: 1),
      itemStart: _readInt(payload["itemStart"], fallback: 0),
      itemEnd: _readInt(payload["itemEnd"], fallback: 0),
      itemTotal: _readInt(payload["itemTotal"], fallback: 0),
    );
  }

  static RoomSyncPayload? fromAccountMessage(Map<String, dynamic> message) {
    final payload = message['payload'];
    final content = payload is Map ? payload['content'] : null;
    if (content is! String) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(content);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;

    final eventType = message['type'];
    final dedicatedType = switch (eventType) {
      'douyinAccountReceived' => SyncAccountType.douyin,
      'kuaishouAccountReceived' => SyncAccountType.kuaishou,
      'huyaAccountReceived' => SyncAccountType.huya,
      'douyuAccountReceived' => SyncAccountType.douyu,
      'xiaohongshuAccountReceived' => SyncAccountType.xiaohongshu,
      _ => null,
    };
    if (eventType != 'biliAccountReceived' && dedicatedType == null) {
      return null;
    }
    String? type = dedicatedType;
    for (final raw in [payload['accountType'], decoded['accountType']]) {
      if (raw == null || (raw is String && raw.trim().isEmpty)) continue;
      final declared = SyncAccountType.parse(raw);
      if (declared == null || (type != null && type != declared)) return null;
      type = declared;
    }
    return RoomSyncPayload(
      overlay: payload['overlay'] == true,
      content: content,
      accountType: type ?? SyncAccountType.bilibili,
    );
  }

  bool get isLastChunk => chunkIndex >= chunkTotal;

  static int _readInt(dynamic value, {required int fallback}) {
    if (value == null) return fallback;
    return int.tryParse(value.toString()) ?? -1;
  }
}

typedef _Key = (String, String, String);

class _Batch {
  _Batch(this.first);
  final RoomSyncPayload first;
  final rows = <dynamic>[];
  int next = 1;
  int bytes = 0;
  Timer? timeout;
}

/// 同一房间的导入串行执行。所有分段校验通过后才允许覆盖本地数据。
class RoomSyncInbox {
  final _pending = <_Key, _Batch>{};
  Future<void> _tail = Future.value();
  int _generation = 0;
  final void Function(String kind)? onTimeout;
  RoomSyncInbox({this.onTimeout});

  void clear() {
    _generation++;
    for (final batch in _pending.values) {
      batch.timeout?.cancel();
    }
    _pending.clear();
  }

  Future<void> receive(
    String kind,
    RoomSyncPayload input,
    Future<void> Function(RoomSyncPayload) apply,
  ) {
    final generation = _generation;
    final task = _tail.then((_) async {
      if (generation != _generation) return;
      final payload = _assemble(kind, input);
      if (payload != null) await apply(payload);
    });
    _tail = task.catchError((Object _) {});
    return task;
  }

  RoomSyncPayload? _assemble(String kind, RoomSyncPayload p) {
    final key = (kind, p.senderId, p.batchId);
    final previous = _pending.remove(key);
    previous?.timeout?.cancel();
    const invalid = FormatException('同步分段缺失或顺序错误，请重新发送');
    if (p.chunkTotal < 1 ||
        p.chunkTotal > 1024 ||
        p.chunkIndex < 1 ||
        p.chunkIndex > p.chunkTotal ||
        p.itemStart < 0 ||
        p.itemStart > p.itemEnd ||
        p.itemEnd > p.itemTotal) {
      throw invalid;
    }
    final batch = previous ?? _Batch(p);
    batch.bytes += utf8.encode(p.content).length;
    if (batch.bytes > 64 * 1024 * 1024 ||
        _pending.length >= 4 && p.chunkTotal > 1) {
      throw const FormatException('同步数据过大或同时发送的批次过多');
    }
    final rows = jsonDecode(p.content);
    if (rows is! List ||
        p.chunkIndex != batch.next ||
        p.chunkTotal != batch.first.chunkTotal ||
        p.itemTotal != batch.first.itemTotal ||
        p.itemStart != batch.rows.length ||
        p.chunkIndex > 1 && p.overlay) {
      throw invalid;
    }
    // 旧客户端的单包没有位置字段。
    if (p.chunkTotal == 1 && p.itemTotal == 0 && p.batchId.isEmpty) return p;
    if (p.itemEnd - p.itemStart != rows.length ||
        p.isLastChunk != (p.itemEnd == p.itemTotal) ||
        p.chunkTotal > 1 && rows.isEmpty) {
      throw invalid;
    }
    if (p.chunkTotal == 1) return p;
    batch.rows.addAll(rows);
    if (p.isLastChunk) {
      return RoomSyncPayload(
        content: jsonEncode(batch.rows),
        overlay: batch.first.overlay,
        senderId: p.senderId,
        batchId: p.batchId,
        itemEnd: p.itemTotal,
        itemTotal: p.itemTotal,
      );
    }
    batch.next++;
    batch.timeout = Timer(const Duration(seconds: 45), () {
      _pending.remove(key);
      onTimeout?.call(kind);
    });
    _pending[key] = batch;
    return null;
  }
}
