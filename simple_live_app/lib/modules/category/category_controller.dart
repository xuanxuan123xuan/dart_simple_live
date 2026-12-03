import 'dart:async';

import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/site_tabs_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';

class CategoryController extends SiteTabsController {
  StreamSubscription<dynamic>? streamSubscription;
  @override
  void onInit() {
    streamSubscription = EventBus.instance.listen(
      EventBus.kBottomNavigationBarClicked,
      (index) {
        if (index == 2) {
          refreshOrScrollTop();
        }
      },
    );
    super.onInit();
  }

  @override
  void ensureSiteController(Site site) {
    if (!Get.isRegistered<CategoryListController>(tag: site.id)) {
      Get.put(CategoryListController(site), tag: site.id);
    }
  }

  void refreshOrScrollTop() {
    final current = tabs.sites[tabController.index];
    final controller = Get.find<CategoryListController>(tag: current.id);
    if (controller.scrollController.hasClients) {
      controller.scrollToTopOrRefresh();
    }
  }

  @override
  void onClose() {
    streamSubscription?.cancel();
    super.onClose();
  }
}
