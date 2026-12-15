import 'package:flutter/material.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_core/simple_live_core.dart';

bool usesMappedCategoryIcon(String siteId) =>
    siteId == Constant.kDouyin || siteId == Constant.kXiaohongshu;

/// 只复用用户已加载的 B 站目录，读取小红书缓存时也能直接使用内置映射。
class CategoryImages extends ChangeNotifier {
  final _bilibili = <String, String>{};

  void rememberBilibili(List<LiveCategory> categories) {
    final images = <String, String>{};
    for (final root in categories) {
      for (final child in root.children) {
        final name = child.name.trim().toLowerCase();
        final url = XiaohongshuDiscoveryClient.categoryImageUrl(child.pic);
        if (name.isNotEmpty && url != null) images.putIfAbsent(name, () => url);
      }
    }
    if (images.isNotEmpty) {
      _bilibili
        ..clear()
        ..addAll(images);
      notifyListeners();
    }
  }

  String resolve(String siteId, String name, String? pic) {
    final original = pic?.trim() ?? '';
    if (!usesMappedCategoryIcon(siteId)) return original;
    final matched = _bilibili[name.trim().toLowerCase()];
    if (matched != null) return matched;
    final host = Uri.tryParse(original)?.host ?? '';
    if (host.endsWith('.hdslb.com') || host.endsWith('.biliimg.com')) {
      return original;
    }
    return bilibiliCategoryImage(name) ?? original;
  }
}

final categoryImages = CategoryImages();

class CategoryTileImage extends StatelessWidget {
  const CategoryTileImage({
    required this.siteId,
    required this.name,
    required this.pic,
    required this.fallback,
    super.key,
  });

  final String siteId;
  final String name;
  final String? pic;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final mapped = usesMappedCategoryIcon(siteId);
    Widget buildImage() {
      final url = categoryImages.resolve(siteId, name, pic);
      if (url.isEmpty) return fallback;
      return NetImage(
        url,
        width: 40,
        height: 40,
        borderRadius: 8,
        errorWidget: mapped ? fallback : null,
      );
    }

    if (!mapped) return buildImage();
    return ListenableBuilder(
      listenable: categoryImages,
      builder: (_, __) => buildImage(),
    );
  }
}

IconData localCategoryIcon(String name) {
  if (name.contains("射击")) return Icons.my_location_rounded;
  if (name.toUpperCase().contains("MOBA") || name.contains("对战")) {
    return Icons.sports_martial_arts_rounded;
  }
  if (name.contains("手工")) return Icons.content_cut_rounded;
  if (name.contains("萌宠")) return Icons.pets_rounded;
  if (name.contains("运动")) return Icons.sports_basketball_rounded;
  if (name.contains("游戏") || name.contains("电竞") || name.contains("手游")) {
    return Icons.sports_esports_rounded;
  }
  if (name.contains("唱") || name.contains("音乐") || name.contains("电台")) {
    return Icons.music_note_rounded;
  }
  if (name.contains("舞") || name.contains("颜值") || name.contains("才艺")) {
    return Icons.auto_awesome_rounded;
  }
  if (name.contains("聊天") || name.contains("交友") || name.contains("情感")) {
    return Icons.forum_rounded;
  }
  if (name.contains("美食") || name.contains("吃")) {
    return Icons.restaurant_rounded;
  }
  if (name.contains("户外") || name.contains("旅行") || name.contains("生活")) {
    return Icons.park_rounded;
  }
  if (name.contains("体育") || name.contains("健身")) {
    return Icons.sports_basketball_rounded;
  }
  if (name.contains("汽车") || name.contains("车")) {
    return Icons.directions_car_rounded;
  }
  if (name.contains("知识") || name.contains("教育") || name.contains("课堂")) {
    return Icons.school_rounded;
  }
  if (name.contains("二次元") || name.contains("动漫")) {
    return Icons.face_retouching_natural_rounded;
  }
  if (name.contains("财经") || name.contains("股票")) {
    return Icons.trending_up_rounded;
  }
  if (name.contains("科技") || name.contains("数码")) {
    return Icons.memory_rounded;
  }
  if (name.contains("影视") || name.contains("电影") || name.contains("综艺")) {
    return Icons.movie_rounded;
  }
  if (name.contains("购物") || name.contains("电商")) {
    return Icons.shopping_bag_rounded;
  }
  if (name.contains("宠物")) {
    return Icons.pets_rounded;
  }
  return Icons.grid_view_rounded;
}
