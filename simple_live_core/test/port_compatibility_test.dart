import 'dart:io';
import 'dart:convert';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void main() {
  test('Apple TV 与 Dart 共享标签同步样例', () {
    final data = jsonDecode(
        File('../simple_live_tvos_native/Tests/Fixtures/tag-merge-v4.json')
            .readAsStringSync());
    final state = FollowTagState.fromRow({
      'tagNames': ['游戏', '赛事']
    });
    final incoming = FollowTagState.fromRow(data['followUsers'].single);
    state.merge(incoming);
    state.merge(incoming);
    state.merge(FollowTagState.fromRow({'tag': '游戏'}));
    expect(state.names, unorderedEquals(['常看', '赛事']));
  });

  test('按拼音和英文名称排序，允许空名称与符号', () {
    final order = LiveTextOrder();
    expect(['张三', '阿明', 'Bob', ''].toList()..sort(order.compare),
        ['', '阿明', 'Bob', '张三']);
    expect(order.compare('⭐', '⭐'), 0);
  });

  test('虎牙普通画质及登录过期回退 H264', () {
    final site = HuyaSite();
    expect(site.resolveCodecForQuality('原画'), 264);
    site.setCustomCookie('test=1');
    expect(site.resolveCodecForQuality('原画 HDR'), 265);
    expect(site.resolveCodecForQuality('高清'), 264);
    site.setCustomCookie('test=1', expiresAt: DateTime(2000));
    expect(site.resolveCodecForQuality('蓝光'), 264);
    expect(site.customCookie, isEmpty);
    site.setCustomCookie('');
    expect(site.resolveCodecForQuality('蓝光'), 264);
  });

  test('同一标签的离线重加与删除合并后可收敛', () {
    final first = FollowTagState.fromRow({'tag': '游戏'});
    final second = FollowTagState.fromRow({'tag': '游戏'});
    first.edit(token: () => 'phone', remove: ['游戏'], add: ['常看']);
    second.edit(token: () => 'tv', add: ['赛事']);
    final snapshot = second.toJson();
    second.merge(first);
    expect(second.names, unorderedEquals(['常看', '赛事']));
    first.merge(second);
    first.merge(FollowTagState.fromRow({'tagState': snapshot}));
    expect(first.toJson(), second.toJson());
    first.edit(token: () => 'new', add: ['游戏']);
    second.merge(first);
    expect(second.names, contains('游戏'));
  });
}
