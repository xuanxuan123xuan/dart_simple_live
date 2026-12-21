import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/bulk_data_import_service.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';

/// 上游 FollowService.generateJson() 的输出格式：顶层数组，
/// 标签内嵌在每项的 tag 字段里，没有独立标签列表。
String upstreamFollowExport() {
  return jsonEncode([
    {
      "siteId": "bilibili",
      "id": "bilibili_123",
      "roomId": "123",
      "userName": "主播A",
      "face": "https://example.com/a.png",
      "addTime": "2026-01-01 00:00:00.000",
      "tag": "全部",
      "isSpecialFollow": false,
    },
    {
      "siteId": "douyu",
      "id": "douyu_456",
      "roomId": "456",
      "userName": "主播B",
      "face": "https://example.com/b.png",
      "addTime": "2026-01-02 00:00:00.000",
      "tag": "常看",
      "isSpecialFollow": true,
    },
    {
      "siteId": "huya",
      "id": "huya_789",
      "roomId": "789",
      "userName": "主播C",
      "face": "https://example.com/c.png",
      "addTime": "2026-01-03 00:00:00.000",
      "tag": "常看",
      "isSpecialFollow": false,
    },
  ]);
}

void main() {
  late Directory hiveDirectory;
  late DBService db;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'upstream_follow_import_test_',
    );
    Hive.init(hiveDirectory.path);
    Hive.registerAdapter(FollowUserAdapter());
    Hive.registerAdapter(HistoryAdapter());
    Hive.registerAdapter(FollowUserTagAdapter());
  });

  setUp(() async {
    db = DBService();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    db.followBox = await Hive.openBox<FollowUser>('follow_$stamp');
    db.tagBox = await Hive.openBox<FollowUserTag>('tag_$stamp');
    db.historyBox = await Hive.openBox<History>('history_$stamp');
    Get.put<DBService>(db);
  });

  tearDown(() async {
    await db.followBox.deleteFromDisk();
    await db.tagBox.deleteFromDisk();
    await db.historyBox.deleteFromDisk();
    Get.reset();
  });

  tearDownAll(() async {
    await Hive.close();
    if (hiveDirectory.existsSync()) {
      hiveDirectory.deleteSync(recursive: true);
    }
  });

  test('上游关注文件被识别为关注，并按 tag 字段重建标签', () async {
    final content = upstreamFollowExport();
    final inspection = ProfileBackupService().inspectProfileJson(content);

    // 识别侧：必须是关注，不能被误判成标签。
    expect(inspection.availableCategories, [ProfileCategory.follows]);
    expect(
      inspection.categories[ProfileCategory.follows]!.detail,
      "3 个关注",
    );

    // 落库侧：走与导入相同的批量服务，验证真的进了关注表。
    final result = await BulkDataImportService.importFollowUsers(
      jsonDecode(content),
      syncTagsFromUserField: true,
    );

    expect(result.imported, 3);
    expect(result.skipped, 0);
    expect(db.followBox.length, 3);

    final bilibili = db.followBox.get('bilibili_123');
    expect(bilibili, isNotNull);
    expect(bilibili!.userName, '主播A');
    expect(bilibili.roomId, '123');
    expect(db.followBox.get('douyu_456')!.isSpecialFollow, isTrue);

    // 「全部」不该变成一个真实标签，「常看」应该建出来并含两个成员。
    final tags = db.tagBox.values.toList();
    expect(tags.map((e) => e.tag), ['常看']);
    expect(
      tags.single.userId..sort(),
      ['douyu_456', 'huya_789'],
    );
  });

  test('关注项缺少 roomId/siteId 时被跳过而非写入脏数据', () async {
    final result = await BulkDataImportService.importFollowUsers(
      jsonDecode(jsonEncode([
        {"siteId": "bilibili", "roomId": "1", "userName": "有效"},
        {"userName": "缺少房间号"},
        {"siteId": "", "roomId": "", "userName": "空字段"},
      ])),
      syncTagsFromUserField: true,
    );

    expect(result.imported, 1);
    expect(result.skipped, 2);
    expect(db.followBox.length, 1);
    expect(db.followBox.values.single.userName, '有效');
  });

  test('顶层数组的历史文件进历史表，不会串到关注表', () async {
    final content = jsonEncode([
      {
        "id": "bilibili_1",
        "roomId": "1",
        "siteId": "bilibili",
        "userName": "主播A",
        "face": "",
        "updateTime": "2026-01-01 10:00:00.000",
      },
    ]);

    final inspection = ProfileBackupService().inspectProfileJson(content);
    expect(inspection.availableCategories, [ProfileCategory.histories]);

    final result = await BulkDataImportService.importHistories(
      jsonDecode(content),
    );

    expect(result.imported, 1);
    expect(db.historyBox.length, 1);
    expect(db.followBox.length, 0);
  });

  test('带独立标签列表的数据仍按标签表导入', () async {
    final content = jsonEncode([
      {
        "id": "t1",
        "tag": "常看",
        "userId": ["bilibili_1", "douyu_2"]
      },
    ]);

    final inspection = ProfileBackupService().inspectProfileJson(content);
    expect(
      inspection.categories[ProfileCategory.follows]!.detail,
      "1 个标签",
    );

    final result = await BulkDataImportService.importFollowTags(
      jsonDecode(content),
    );

    expect(result.imported, 1);
    expect(db.tagBox.length, 1);
    expect(db.tagBox.values.single.userId, ['bilibili_1', 'douyu_2']);
    expect(db.followBox.length, 0);
  });

  test('旧备份合并时保留已知的小红书主播 ID', () async {
    const hostId = '5eafa4cc0000000001005613';
    await db.followBox.put(
      'xiaohongshu_123',
      FollowUser(
        id: 'xiaohongshu_123',
        roomId: '123',
        siteId: 'xiaohongshu',
        userName: '主播',
        face: '',
        addTime: DateTime(2026),
        xiaohongshuHostId: hostId,
      ),
    );
    await BulkDataImportService.importFollowUsers([
      {
        'id': 'xiaohongshu_123',
        'roomId': '123',
        'siteId': 'xiaohongshu',
        'userName': '旧备份',
      },
    ]);
    expect(db.followBox.get('xiaohongshu_123')?.xiaohongshuHostId, hostId);

    await db.historyBox.put(
      'xiaohongshu_123',
      History(
        id: 'xiaohongshu_123',
        roomId: '123',
        siteId: 'xiaohongshu',
        userName: '主播',
        face: '',
        updateTime: DateTime(2026, 10, 16),
        xiaohongshuHostId: hostId,
      ),
    );
    await BulkDataImportService.importHistories([
      {
        'id': 'xiaohongshu_123',
        'roomId': '123',
        'siteId': 'xiaohongshu',
        'userName': '旧备份',
        'updateTime': '2026-10-15T00:00:00.000',
      },
    ]);
    expect(db.historyBox.get('xiaohongshu_123')?.xiaohongshuHostId, hostId);
  });

  test('新备份的小红书主播 ID 在关注和历史导入后保留', () async {
    const hostId = '5eafa4cc0000000001005613';
    await BulkDataImportService.importFollowUsers([
      {
        'id': 'xiaohongshu_123',
        'roomId': '123',
        'siteId': 'xiaohongshu',
        'userName': '主播',
        'xiaohongshuHostId': hostId,
      },
    ]);
    await BulkDataImportService.importHistories([
      {
        'id': 'xiaohongshu_123',
        'roomId': '123',
        'siteId': 'xiaohongshu',
        'userName': '主播',
        'updateTime': '2026-10-16T00:00:00.000',
        'xiaohongshuHostId': hostId,
      },
    ]);
    expect(db.followBox.get('xiaohongshu_123')?.xiaohongshuHostId, hostId);
    expect(db.historyBox.get('xiaohongshu_123')?.xiaohongshuHostId, hostId);
  });

  test('手动同步合并标签增删，重放旧数据不复活已删除标签，覆盖可还原', () async {
    final base = <String, dynamic>{
      'siteId': 'huya',
      'roomId': '1',
      'tag': '游戏'
    };
    final a = FollowUser.fromJson(base);
    final b = FollowUser.fromJson(base);
    a.tags = a.tags..edit(token: () => 'a', remove: ['游戏'], add: ['音乐']);
    b.tags = b.tags..edit(token: () => 'b', add: ['体育']);
    await db.addFollow(a);
    await BulkDataImportService.importFollowUsers([b.toJson()]);
    await BulkDataImportService.importFollowUsers([base]);
    await BulkDataImportService.importFollowTags([
      {
        'id': 'old',
        'tag': '游戏',
        'userId': [a.id]
      },
      {
        'id': 'extra',
        'tag': '直播',
        'userId': [a.id]
      },
    ]);
    final boxName = db.followBox.name;
    await db.followBox.close();
    db.followBox = await Hive.openBox<FollowUser>(boxName);
    final merged = db.followBox.get(a.id)!;
    expect(merged.tagNames, unorderedEquals(['音乐', '体育', '直播']));
    expect(db.getFollowTag('游戏')!.userId, isEmpty);
    expect(db.getFollowTag('音乐')!.userId, [a.id]);
    merged.tags = merged.tags..edit(token: () => 'new', add: ['游戏']);
    await db.addFollow(merged);
    await BulkDataImportService.importFollowUsers([a.toJson()]);
    expect(db.followBox.get(a.id)!.tagNames, contains('游戏'));
    await BulkDataImportService.importFollowUsers([base], overwrite: true);
    expect(db.followBox.get(a.id)!.tagNames, ['游戏']);
  });
}
