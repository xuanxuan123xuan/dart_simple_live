import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

/// 构造一条斗鱼 STT 报文：`[4B 长度][4B 长度][2B 689][1B 加密][1B 保留][正文][1B 0]`。
/// 长度字段 = 正文长 + 9（斗鱼数的是去掉第一个长度字段之后的长度）。
List<int> packet(String body) {
  final bodyBytes = utf8.encode(body);
  final len = bodyBytes.length + 9;
  final out = BytesBuilder();
  final head = ByteData(12);
  head.setUint32(0, len, Endian.little);
  head.setUint32(4, len, Endian.little);
  head.setUint16(8, 689, Endian.little);
  head.setUint8(10, 0);
  head.setUint8(11, 0);
  out.add(head.buffer.asUint8List());
  out.add(bodyBytes);
  out.addByte(0);
  return out.toBytes();
}

String chatPacket({
  required String txt,
  String nn = 'tester',
  bool withDms = true,
  int col = 0,
}) {
  final fields = <String>[
    'type@=chatmsg',
    'uid@=123',
    'nn@=$nn',
    'txt@=$txt',
    'col@=$col',
    'rid@=6979222',
    if (withDms) 'dms@=10000',
  ];
  return '${fields.join('/')}/';
}

void main() {
  group('deserializeDouyuAll', () {
    test('解出单个 WS 帧里的多条报文', () {
      final danmaku = DouyuDanmaku();
      final frame = <int>[
        ...packet('type@=loginres/status@=1/'),
        ...packet(chatPacket(txt: '第一条')),
        ...packet(chatPacket(txt: '第二条')),
        ...packet(chatPacket(txt: '第三条')),
      ];
      final all = danmaku.deserializeDouyuAll(frame);
      expect(all, hasLength(4));
      expect(all[0], contains('loginres'));
      expect(all[1], contains('第一条'));
      expect(all[3], contains('第三条'));
    });

    test('单条报文照常解出（旧行为兼容）', () {
      final danmaku = DouyuDanmaku();
      final all = danmaku.deserializeDouyuAll(packet(chatPacket(txt: 'hi')));
      expect(all, hasLength(1));
      expect(all.single, contains('txt@=hi'));
    });

    test('长度自洽性不成立时停止，不猜后续内容', () {
      final danmaku = DouyuDanmaku();
      final good = packet(chatPacket(txt: 'good'));
      // 伪造一条长度超出剩余缓冲的坏报文
      final bad = ByteData(12);
      bad.setUint32(0, 999999, Endian.little);
      bad.setUint32(4, 999999, Endian.little);
      bad.setUint16(8, 689, Endian.little);
      final frame = <int>[
        ...good,
        ...bad.buffer.asUint8List(),
        ...packet('type@=x/')
      ];
      final all = danmaku.deserializeDouyuAll(frame);
      expect(all, hasLength(1));
      expect(all.single, contains('good'));
    });

    test('结尾分隔符不是 0 时判定帧已错位，停止解析', () {
      final danmaku = DouyuDanmaku();
      final broken = packet(chatPacket(txt: 'a'));
      broken[broken.length - 1] = 7; // 破坏终止符
      final frame = <int>[...broken, ...packet(chatPacket(txt: 'b'))];
      final all = danmaku.deserializeDouyuAll(frame);
      expect(all, isEmpty);
    });

    test('空缓冲返回空列表', () {
      expect(DouyuDanmaku().deserializeDouyuAll(<int>[]), isEmpty);
    });
  });

  group('decodeMessage', () {
    test('一个帧里的多条弹幕全部上报（旧实现只报第一条）', () {
      final danmaku = DouyuDanmaku();
      final got = <LiveMessage>[];
      danmaku.onMessage = got.add;
      final frame = <int>[
        ...packet(chatPacket(txt: '一')),
        ...packet(chatPacket(txt: '二')),
        ...packet(chatPacket(txt: '三')),
      ];
      danmaku.decodeMessage(frame);
      expect(got.map((m) => m.message), ['一', '二', '三']);
    });

    test('不带 dms 字段的真实弹幕不再被丢弃', () {
      final danmaku = DouyuDanmaku();
      final got = <LiveMessage>[];
      danmaku.onMessage = got.add;
      danmaku.decodeMessage(packet(chatPacket(txt: '没有dms', withDms: false)));
      expect(got, hasLength(1));
      expect(got.single.message, '没有dms');
      expect(got.single.userName, 'tester');
    });

    test('空正文仍然丢弃', () {
      final danmaku = DouyuDanmaku();
      final got = <LiveMessage>[];
      danmaku.onMessage = got.add;
      danmaku.decodeMessage(packet(chatPacket(txt: '   ')));
      danmaku.decodeMessage(packet(chatPacket(txt: '')));
      expect(got, isEmpty);
    });

    test('非 chatmsg 报文不上报弹幕', () {
      final danmaku = DouyuDanmaku();
      final got = <LiveMessage>[];
      danmaku.onMessage = got.add;
      danmaku.decodeMessage(packet('type@=loginres/status@=1/'));
      danmaku.decodeMessage(packet('type@=err/error@=bad/'));
      expect(got, isEmpty);
    });

    test('col 颜色映射仍然生效', () {
      final danmaku = DouyuDanmaku();
      final got = <LiveMessage>[];
      danmaku.onMessage = got.add;
      danmaku.decodeMessage(packet(chatPacket(txt: 'red', col: 1)));
      // LiveMessageColor 未覆写 ==，按字段比较。
      expect(got.single.color.r, 255);
      expect(got.single.color.g, 0);
      expect(got.single.color.b, 0);
    });

    test('一条报文内含 // 分隔的多组字段时逐组处理', () {
      final danmaku = DouyuDanmaku();
      final got = <LiveMessage>[];
      danmaku.onMessage = got.add;
      danmaku.decodeMessage(
        packet('${chatPacket(txt: 'A')}/${chatPacket(txt: 'B')}'),
      );
      expect(got.map((m) => m.message), ['A', 'B']);
    });
  });

  group('serializeDouyu', () {
    test('发出的报文能被自己的解包器还原', () {
      final danmaku = DouyuDanmaku();
      final data = danmaku.serializeDouyu('type@=loginreq/roomid@=6979222/');
      final all = danmaku.deserializeDouyuAll(data);
      expect(all, hasLength(1));
      expect(all.single, 'type@=loginreq/roomid@=6979222/');
    });
  });

  // 斗鱼服务端在只收到 loginreq、没收到 joingroup 时，照样回 loginres、照样每
  // 45 秒发 pingreq，但零弹幕且永不自行恢复 —— 界面却已经提示「弹幕服务器
  // 连接成功」。所以进房需要单独一条确认链，且确认条件不能是 loginres。
  group('进房确认链', () {
    test('loginres 与 pingreq 不算进房成功', () {
      final danmaku = DouyuDanmaku();
      danmaku.joinRoom('6979222');
      expect(danmaku.joinAttempts, 1);
      expect(danmaku.joinRetryPending, isTrue);
      danmaku.decodeMessage(packet('type@=loginres/userid@=0/'));
      danmaku.decodeMessage(packet('type@=pingreq/tick@=123/'));
      expect(danmaku.roomTrafficSeen, isFalse);
      expect(danmaku.joinRetryPending, isTrue);
    });

    test('任何业务报文即认定订阅生效，并停止补发', () {
      final danmaku = DouyuDanmaku();
      danmaku.joinRoom('6979222');
      danmaku.decodeMessage(packet('type@=uenter/uid@=1/nn@=x/'));
      expect(danmaku.roomTrafficSeen, isTrue);
      expect(danmaku.joinRetryPending, isFalse);
      // 订阅已确认，但仍没有弹幕 → 挂上「暂无弹幕」的预备提示。
      expect(danmaku.quietHintPending, isTrue);
    });

    // 服务端拒绝订阅（房间不存在/被风控）时回的是错误包。若把它算作"房间有
    // 内容"，补发订阅会被立刻取消，界面上只剩一句"连接成功"而永远没有弹幕。
    test('err / error 错误包不算进房成功，仍继续补发订阅', () {
      final danmaku = DouyuDanmaku();
      danmaku.joinRoom('6979222');
      danmaku.decodeMessage(packet('type@=err/rid@=6979222/error@=1/'));
      danmaku.decodeMessage(packet('type@=error/msg@=denied/'));
      expect(danmaku.roomTrafficSeen, isFalse);
      expect(danmaku.joinRetryPending, isTrue);
      expect(danmaku.quietHintPending, isFalse);
    });

    // 实测：45s 发出 mrkl 心跳后约 130ms 会收到一条 `type@=mrkl/` 下行 —— 服务端
    // 把自己发出的心跳原样回显。它是自己造的下行流量，跟房间有没有订阅上无关。
    // 若算作"房间有内容"，整条进房确认链每 45 秒被自己骗一次。
    test('mrkl 心跳回显不算进房成功', () {
      final danmaku = DouyuDanmaku();
      danmaku.joinRoom('6979222');
      danmaku.decodeMessage(packet('type@=mrkl/'));
      expect(danmaku.roomTrafficSeen, isFalse);
      expect(danmaku.joinRetryPending, isTrue);
      expect(danmaku.quietHintPending, isFalse);
    });

    // 实测每次新建 WebSocket 都能 150ms 内收到弹幕，而在同一条连接上反复补发
    // joingroup 有时就是收不到接受（服务端侧这次订阅没生效）。所以补发用尽后
    // 必须换一条连接，且要有上限（录像房也走这条路，否则无休止重连）。
    test('补发用尽后会重建连接，且有次数上限', () {
      final source = File(
        'lib/src/danmaku/douyu_danmaku.dart',
      ).readAsStringSync();
      expect(source, contains('_maybeRebuildForSilence()'));
      expect(source, contains('static const int kMaxSilenceRebuilds'));
      expect(source, contains('webScoketUtils?.reconnect()'));
      // 上限必须存在且在自增之前判定，否则计数会被绕过。
      final guard = RegExp(
        r'if \(_silenceRebuilds >= kMaxSilenceRebuilds\) \{\s*\n\s*return;',
      );
      expect(guard.hasMatch(source), isTrue);
    });

    test('收到第一条弹幕后撤掉「暂无弹幕」提示', () {
      final danmaku = DouyuDanmaku();
      final got = <LiveMessage>[];
      danmaku.onMessage = got.add;
      danmaku.joinRoom('6979222');
      danmaku.decodeMessage(packet('type@=uenter/uid@=1/nn@=x/'));
      expect(danmaku.quietHintPending, isTrue);
      danmaku.decodeMessage(packet(chatPacket(txt: '有弹幕了')));
      expect(got, hasLength(1));
      expect(danmaku.quietHintPending, isFalse);
    });

    test('订阅已确认后不再安排补发', () {
      final danmaku = DouyuDanmaku();
      danmaku.decodeMessage(packet('type@=dgb/did@=1/'));
      expect(danmaku.roomTrafficSeen, isTrue);
      danmaku.joinRoom('6979222');
      expect(danmaku.joinRetryPending, isFalse);
    });

    test('空房间号不发进房请求', () {
      final danmaku = DouyuDanmaku();
      danmaku.joinRoom('');
      expect(danmaku.joinAttempts, 0);
      expect(danmaku.joinRetryPending, isFalse);
    });

    test('补发用尽必须上报，不能只留一句「连接成功」', () {
      final source = File(
        'lib/src/danmaku/douyu_danmaku.dart',
      ).readAsStringSync();
      expect(source, contains('onNotice?.call("弹幕暂无数据'));
      expect(source, contains('if (_joinAttempts >= kMaxJoinAttempts)'));
      // 提示文案要同时覆盖「订阅未生效」与「房间本来就静默」两种可能：
      // 录像房/无人房同样是 loginres + pingreq + 零弹幕，协议上区分不了。
      final notice = RegExp(
        r'onNotice\?\.call\("([^"]+)"\)',
      ).firstMatch(source)!.group(1)!;
      expect(notice, contains('录像'));
      expect(notice, contains('重进'));
    });
  });
}
