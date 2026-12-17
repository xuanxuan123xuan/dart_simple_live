import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';

class AppleMenuNavigation extends NavigatorObserver {
  // 返回动画期间控制器可能仍在，按实际路由判断能否复用页面。
  final _pages = <String, Route<dynamic>>{};

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _pages.removeWhere((_, route) => !route.isActive);
    final name = topRoute.settings.name;
    if (name == RoutePath.kSearch || name == RoutePath.kHistory) {
      _pages[name!] = topRoute;
    }
  }

  Future<void> handle(MethodCall call) async {
    switch (call.method) {
      case "openHome":
        _selectTab(Constant.allHomePages["recommend"]!);
      case "openFollow":
        _selectTab(Constant.allHomePages["follow"]!);
      case "openSearch":
        if (!_returnToPage(RoutePath.kSearch)) {
          Get.toNamed(RoutePath.kSearch);
        }
      case "openHistory":
        if (_returnToPage(RoutePath.kHistory)) return;
        if (Uri.tryParse(Get.currentRoute)?.path == RoutePath.kLiveRoomDetail &&
            Get.isRegistered<LiveRoomController>()) {
          Get.find<LiveRoomController>().openHistoryPage();
        } else {
          AppNavigator.toHistory();
        }
      case "openSettings":
        Get.toNamed(RoutePath.kSettings);
      case "openHelp":
        Get.toNamed(RoutePath.kHelp);
      case "openAbout":
        Get.toNamed(RoutePath.kAbout);
      case "openUpdate":
        Get.toNamed(RoutePath.kAppUpdate);
      case "openProfileBackup":
        Get.toNamed(RoutePath.kProfileBackup);
    }
  }

  void _selectTab(HomePageItem destination) {
    if (!Get.isRegistered<IndexedController>()) return;
    final root = Get.find<IndexedController>();
    final position =
        root.items.indexWhere((item) => item.index == destination.index);
    if (position < 0) return;

    // 先回到主页面，让首次创建的标签控制器绑定到主路由。
    Get.until(
        (route) => route.isFirst || route.settings.name == RoutePath.kIndex);
    if (root.index.value != position) root.setIndex(position);
  }

  bool _returnToPage(String name) {
    final page = _pages[name];
    if (page == null || !page.isActive) return false;
    navigator!.popUntil((route) => route == page);
    return true;
  }
}
