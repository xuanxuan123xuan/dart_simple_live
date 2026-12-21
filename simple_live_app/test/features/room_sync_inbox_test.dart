import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/room_sync_inbox.dart';

void main() {
  RoomSyncPayload part(int n,
          {String sender = 'a', String batch = '1', int count = 2}) =>
      RoomSyncPayload.fromMap({
        'senderId': sender,
        'batchId': batch,
        'content': jsonEncode([n]),
        'overlay': n == 1,
        'chunkIndex': n,
        'chunkTotal': count,
        'itemStart': n - 1,
        'itemEnd': n,
        'itemTotal': count,
      });

  test('交错批次、设备和类别独立组装，只按完整批次串行导入', () async {
    final inbox = RoomSyncInbox();
    final log = <String>[];
    Future<void> apply(RoomSyncPayload p) async {
      expect(p.overlay, isTrue);
      expect(jsonDecode(p.content), [1, 2]);
      log.add(p.senderId + p.batchId);
      await Future<void>.delayed(Duration.zero);
      log.add('done');
    }

    await Future.wait([
      inbox.receive('关注', part(1), apply),
      inbox.receive('关注', part(1, sender: 'b'), apply),
      inbox.receive('关注', part(1, batch: '2'), apply),
      inbox.receive('历史', part(1), apply),
      inbox.receive('关注', part(2, sender: 'b'), apply),
      inbox.receive('关注', part(2), apply),
      inbox.receive('历史', part(2), apply),
      inbox.receive('关注', part(2, batch: '2'), apply),
    ]);
    expect(log, ['b1', 'done', 'a1', 'done', 'a1', 'done', 'a2', 'done']);
  });

  test('缺片、重复、断线和无效计数均不触发覆盖，后续旧端单包仍可导入', () async {
    final inbox = RoomSyncInbox();
    final received = <String>[];
    Future<void> send(RoomSyncPayload p) =>
        inbox.receive('关注', p, (data) async {
          received.add(data.content);
        });
    await send(part(1, count: 3));
    await expectLater(send(part(3, count: 3)), throwsFormatException);
    await send(part(1));
    await expectLater(send(part(1)), throwsFormatException);
    await expectLater(send(part(2)), throwsFormatException);
    await send(part(1));
    inbox.clear();
    await expectLater(send(part(2)), throwsFormatException);
    await expectLater(
        send(RoomSyncPayload.fromMap({'content': '[]', 'chunkTotal': 'bad'})),
        throwsFormatException);
    expect(received, isEmpty);
    await send(RoomSyncPayload.fromMap({'content': '[42]'}));
    expect(received, ['[42]']);
  });
}
