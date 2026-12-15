import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/category/local_category_icon.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  for (final site in [Constant.kDouyin, Constant.kXiaohongshu]) {
    test('$site uses built-in Bilibili pictures before the catalog loads', () {
      final images = CategoryImages();
      final game = images.resolve(site, '游戏', 'https://example.org/game');
      expect(game, startsWith('https://i0.hdslb.com/'));
      expect(images.resolve(site, '音乐', null), isNot(game));
      expect(images.resolve(site, ' CS:GO ', null),
          images.resolve(site, 'CS2', null));
      expect(images.resolve(site, 'CS2', null), isNotEmpty);
      expect(images.resolve(site, '未知', 'https://example.org/x'),
          'https://example.org/x');
      expect(images.resolve(site, '未知', null), isEmpty);
    });

    test('$site uses a loaded Bilibili category by name, ignoring foreign ids',
        () {
      final images = CategoryImages();
      var refreshed = false;
      images.addListener(() => refreshed = true);
      images.rememberBilibili([
        LiveCategory(id: 'root', name: '分类', children: [
          LiveSubCategory(
              id: '101',
              name: ' 手工 ',
              parentId: 'root',
              pic: '//i0.hdslb.com/craft.png'),
          LiveSubCategory(
              id: '102', name: '音乐', parentId: 'root', pic: '@100w.png'),
        ]),
      ]);
      expect(refreshed, isTrue);
      expect(
          images.resolve(site, '手工', null), 'https://i0.hdslb.com/craft.png');
      expect(images.resolve(site, '音乐', null),
          startsWith('https://i0.hdslb.com/'));
      expect(images.resolve(Constant.kDouyu, '手工', 'original'), 'original');
    });
  }
}
