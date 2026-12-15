import 'package:simple_live_core/simple_live_core.dart' show LocalCategoryIcon;
import 'package:simple_live_core/src/douyin_partition_images.dart';
import 'package:test/test.dart';

void main() {
  test('分类名称匹配本地图标，具体游戏类型优先于通用游戏图标', () {
    const groups = {
      LocalCategoryIcon.shooter: ['射击游戏', 'PUBG', 'CS2', '绝地求生'],
      LocalCategoryIcon.battle: ['竞技游戏', 'MOBA', '英雄联盟'],
      LocalCategoryIcon.game: ['游戏', '手游'],
      LocalCategoryIcon.culture: ['文化'],
      LocalCategoryIcon.craft: ['兴趣手工'],
      LocalCategoryIcon.grid: ['全部', '新分区'],
    };
    for (final entry in groups.entries) {
      for (final name in entry.value) {
        expect(LocalCategoryIcon.forName(name), entry.key, reason: name);
      }
    }
  });

  group('isHttpImageUrl', () {
    test('非 URL 字符串返回 false（分区 id 等）', () {
      expect(isHttpImageUrl('101'), isFalse);
      expect(isHttpImageUrl('103'), isFalse);
      expect(isHttpImageUrl('聊天'), isFalse);
      expect(isHttpImageUrl(''), isFalse);
    });

    test('真实 http(s) URL 返回 true', () {
      expect(isHttpImageUrl('https://i0.hdslb.com/bfs/live/a.png'), isTrue);
      expect(isHttpImageUrl('http://x.com/a.png'), isTrue);
    });

    test('非 http(s) 协议返回 false', () {
      expect(isHttpImageUrl('asset://assets/images/a.png'), isFalse);
      expect(isHttpImageUrl('file:///a.png'), isFalse);
      expect(isHttpImageUrl('data:image/png;base64,xxx'), isFalse);
    });
  });
}
