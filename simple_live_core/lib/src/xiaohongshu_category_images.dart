import 'douyin_partition_images.dart';
import 'model/live_category.dart';

String? categoryImageUrl(String? raw) {
  final value = raw?.trim() ?? '';
  final url = value.startsWith('//') ? 'https:$value' : value;
  if (!isHttpImageUrl(url)) return null;
  final uri = Uri.parse(url);
  if (uri.userInfo.isNotEmpty) return null;
  return uri.replace(scheme: 'https').toString();
}

/// Only indexes catalogs that were already loaded by the user.
class XiaohongshuCategoryImages {
  static const _sources = ['bilibili', 'douyu', 'huya', 'kuaishou', 'douyin'];
  final _catalogs = <String, Map<String, String>>{};
  static final _builtIn = {
    for (final entry in douyinPartitionImagesByName.entries)
      entry.key.toLowerCase(): entry.value,
    for (final entry in const {
      '聊天': '101',
      '音乐': '102',
      '游戏': '103',
      '二次元': '104',
      '舞蹈': '105',
      '文化': '106',
      '生活': '107',
      '运动': '108',
    }.entries)
      entry.key: douyinPartitionImages[entry.value]!,
  };

  void remember(String source, List<LiveCategory> categories) {
    if (!_sources.contains(source) || categories.isEmpty) return;
    final images = <String, String>{};
    void add(String title, String? url, List<LiveSubCategory> children) {
      final name = title.trim().toLowerCase();
      final image = categoryImageUrl(url);
      if (name.isNotEmpty && image != null) {
        images.putIfAbsent(name, () => image);
      }
      for (final child in children) {
        add(child.name, child.pic, child.children);
      }
    }

    for (final root in categories) {
      add(root.name, root.pic, root.children);
    }
    _catalogs[source] = images;
  }

  String? resolve(LiveSubCategory item) {
    final original = categoryImageUrl(item.pic);
    if (original != null) return original;
    final name = item.name.trim().toLowerCase();
    final names = <String>{name};
    for (final group in douyinPartitionImageNameAliases) {
      final aliases = group.map((alias) => alias.toLowerCase());
      if (aliases.contains(name)) names.addAll(aliases);
    }
    for (final key in names) {
      for (final source in _sources) {
        final image = _catalogs[source]?[key];
        if (image != null) return image;
      }
    }
    for (final key in names) {
      final image = _builtIn[key];
      if (image != null) return image;
    }
    return null;
  }
}

enum XiaohongshuCategoryIcon {
  grid,
  game,
  music,
  talent,
  chat,
  food,
  life,
  craft,
  sports,
  car,
  education,
  anime,
  finance,
  tech,
  film,
  shopping,
  pets;

  static XiaohongshuCategoryIcon forName(String name) {
    bool matches(List<String> words) => words.any(name.contains);
    if (matches(const ['游戏', '电竞', '手游'])) return game;
    if (matches(const ['唱', '音乐', '电台'])) return music;
    if (matches(const ['舞', '颜值', '才艺'])) return talent;
    if (matches(const ['聊天', '交友', '情感'])) return chat;
    if (matches(const ['美食', '吃'])) return food;
    if (matches(const ['兴趣', '手工', '绘画'])) return craft;
    if (matches(const ['运动', '体育', '健身'])) return sports;
    if (matches(const ['户外', '旅行', '生活'])) return life;
    if (name.contains('车')) return car;
    if (matches(const ['知识', '教育', '课堂'])) return education;
    if (matches(const ['二次元', '动漫'])) return anime;
    if (matches(const ['财经', '股票'])) return finance;
    if (matches(const ['科技', '数码'])) return tech;
    if (matches(const ['影视', '电影', '综艺'])) return film;
    if (matches(const ['购物', '电商'])) return shopping;
    if (matches(const ['萌宠', '宠物'])) return pets;
    return grid;
  }
}
