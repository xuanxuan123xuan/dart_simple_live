import 'dart:async';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

class _Store implements CategorySnapshotStore {
  Map<String, dynamic>? value;
  bool broken = false;

  @override
  Future<Map<String, dynamic>?> read() async {
    if (broken) throw StateError('unavailable');
    return value;
  }

  @override
  Future<void> write(Map<String, dynamic> snapshot) async {
    if (broken) throw StateError('unavailable');
    value = snapshot;
  }
}

class _Bridge implements XiaohongshuDiscoveryRequestBridge {
  int calls = 0;
  FutureOr<List<Map<String, dynamic>>> Function() respond = () => [
        {'id': 0, 'desc': '全部'},
        {'id': 12, 'desc': '游戏'},
      ];

  @override
  Future<dynamic> requestDiscovery({
    required String path,
    Map<String, dynamic> query = const {},
  }) async {
    expect(path, XiaohongshuDiscoveryClient.categoryPath);
    expect(query, isEmpty);
    calls++;
    return {
      'data': {'categories': await respond()}
    };
  }
}

void main() {
  late DateTime now;
  late _Store store;
  late _Bridge bridge;
  XiaohongshuSite createSite() => XiaohongshuSite(
        categorySnapshotStore: store,
        now: () => now,
      )..discoveryRequestBridge = bridge;

  setUp(() {
    now = DateTime.utc(2026, 12, 15);
    store = _Store();
    bridge = _Bridge();
  });

  test('coalesces cold loads and restores the previous directory on restart',
      () async {
    final site = createSite();
    await Future.wait(
        [site.getCategores(), site.getCategores(), site.refreshCategories()]);
    expect(bridge.calls, 1);
    now = now.add(const Duration(hours: 11));
    final restarted = createSite();
    final cached = await restarted.getCategores();
    expect(cached.single.children.map((e) => e.id), ['0', '12']);
    expect((await restarted.categoriesForRelay()).maxAgeSeconds, 3600);
    expect(bridge.calls, 1);
    await restarted.refreshCategories();
    expect(bridge.calls, 2);
    expect((await restarted.categoriesForRelay()).maxAgeSeconds, 43200);
  });

  test(
      'returns stale immediately, publishes one refresh and shares it with relay',
      () async {
    final site = createSite();
    await site.getCategores();
    now = now.add(const Duration(hours: 12));
    final pending = Completer<List<Map<String, dynamic>>>();
    bridge.respond = () => pending.future;
    final update = site.categoryUpdates.first;
    final stale = await site.getCategores();
    expect(stale.single.children.last.name, '游戏');
    final relay = site.categoriesForRelay();
    await site.getCategores();
    expect(bridge.calls, 2);
    pending.complete([
      {'id': 9, 'desc': '萌宠'}
    ]);
    expect((await update).single.children.single.name, '萌宠');
    expect((await relay).categories.single.children.single.id, '9');
    expect((await createSite().getCategores()).single.children.single.id, '9');
    expect(bridge.calls, 2);
  });

  test('empty and failed refreshes preserve the last successful snapshot',
      () async {
    final site = createSite();
    await site.getCategores();
    final saved = store.value;
    bridge.respond = () => [];
    expect((await site.refreshCategories()).single.children.last.name, '游戏');
    bridge.respond = () => throw StateError('unavailable');
    await expectLater(site.refreshCategories(), throwsStateError);
    now = now.add(const Duration(hours: 13));
    final stale = await site.categoriesForRelay();
    expect(stale.maxAgeSeconds, 0);
    expect(stale.categories.single.children.last.name, '游戏');
    expect(store.value, same(saved));
  });

  test('invalid snapshots and storage failures do not prevent loading',
      () async {
    for (final invalid in [
      {'version': 2},
      {'version': 1, 'savedAt': 'broken'},
      {'version': 1, 'savedAt': now.toIso8601String(), 'categories': []},
    ]) {
      store.value = invalid;
      expect((await createSite().getCategores()).single.children, hasLength(2));
    }
    store.broken = true;
    final site = createSite();
    await site.getCategores();
    await site.getCategores();
    expect(bridge.calls, 4);
  });

  test(
      'matches by title, keeps official pictures and updates from loaded catalogs',
      () async {
    final site = createSite();
    bridge.respond = () => [
          {'id': 1, 'desc': '游戏'},
          {'id': 2, 'desc': '音乐', 'icon': '//xhs.example/music.png'},
          {'id': 3, 'desc': 'PUBG'},
          {'id': 4, 'desc': '手工', 'pic': 'invalid'},
        ];
    final original = (await site.getCategores()).single.children;
    expect(original.first.pic, startsWith('https://i0.hdslb.com/'));
    final update = site.categoryUpdates.first;
    site.rememberCategoryImages('douyu', [
      LiveCategory(
          id: '4',
          name: '其他',
          pic: 'https://example.com/wrong',
          children: [
            for (final title in ['游戏', '音乐', '绝地求生'])
              LiveSubCategory(
                  id: '99',
                  name: title,
                  parentId: '4',
                  pic: 'https://example.com/pic'),
          ]),
    ]);
    final children = (await update).single.children;
    expect(children.map((item) => item.pic), [
      'https://example.com/pic',
      'https://xhs.example/music.png',
      'https://example.com/pic',
      null,
    ]);
    expect(children.map((item) => item.id), ['1', '2', '3', '4']);
    expect((await site.getCategores()).single.children.first.pic,
        'https://example.com/pic');
    expect(bridge.calls, 1);
    expect(
        XiaohongshuCategoryIcon.forName('兴趣手工'), XiaohongshuCategoryIcon.craft);
    expect(
        XiaohongshuCategoryIcon.forName('新的分类'), XiaohongshuCategoryIcon.grid);
  });
}
