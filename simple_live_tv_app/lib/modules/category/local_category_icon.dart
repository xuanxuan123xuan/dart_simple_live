import 'package:flutter/material.dart';
import 'package:simple_live_core/simple_live_core.dart' show LocalCategoryIcon;
import 'package:simple_live_tv_app/app/constant.dart';

IconData? localCategoryIcon(String siteId, String name) {
  if (siteId != Constant.kDouyin && siteId != Constant.kXiaohongshu) {
    return null;
  }
  return switch (LocalCategoryIcon.forName(name)) {
    LocalCategoryIcon.grid => Icons.grid_view_rounded,
    LocalCategoryIcon.game => Icons.sports_esports_rounded,
    LocalCategoryIcon.shooter => Icons.my_location_rounded,
    LocalCategoryIcon.battle => Icons.sports_martial_arts_rounded,
    LocalCategoryIcon.singlePlayer => Icons.videogame_asset_rounded,
    LocalCategoryIcon.strategy => Icons.style_rounded,
    LocalCategoryIcon.chess => Icons.extension_rounded,
    LocalCategoryIcon.casual => Icons.casino_rounded,
    LocalCategoryIcon.rolePlaying => Icons.person_rounded,
    LocalCategoryIcon.music => Icons.music_note_rounded,
    LocalCategoryIcon.talent => Icons.auto_awesome_rounded,
    LocalCategoryIcon.dance => Icons.directions_run_rounded,
    LocalCategoryIcon.chat => Icons.forum_rounded,
    LocalCategoryIcon.food => Icons.restaurant_rounded,
    LocalCategoryIcon.life => Icons.park_rounded,
    LocalCategoryIcon.craft => Icons.palette_rounded,
    LocalCategoryIcon.sports => Icons.sports_basketball_rounded,
    LocalCategoryIcon.car => Icons.directions_car_rounded,
    LocalCategoryIcon.education => Icons.school_rounded,
    LocalCategoryIcon.anime => Icons.face_retouching_natural_rounded,
    LocalCategoryIcon.finance => Icons.trending_up_rounded,
    LocalCategoryIcon.tech => Icons.memory_rounded,
    LocalCategoryIcon.film => Icons.movie_rounded,
    LocalCategoryIcon.shopping => Icons.shopping_bag_rounded,
    LocalCategoryIcon.pets => Icons.pets_rounded,
    LocalCategoryIcon.culture => Icons.menu_book_rounded,
  };
}
