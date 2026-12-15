import 'package:flutter/material.dart';
import 'package:simple_live_app/app/constant.dart';

bool usesLocalCategoryIcon(String siteId) =>
    siteId == Constant.kDouyin || siteId == Constant.kXiaohongshu;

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
