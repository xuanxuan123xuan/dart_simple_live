import 'dart:async';

import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/category/local_category_icon.dart';
import 'package:simple_live_core/simple_live_core.dart';

class CategoryListController extends BasePageController<AppLiveCategory> {
  final Site site;
  bool _hasLoadedOnce = false;
  StreamSubscription<List<LiveCategory>>? _categoryUpdates;
  CategoryListController(this.site) {
    final liveSite = site.liveSite;
    if (liveSite is RefreshableCategories) {
      _categoryUpdates = liveSite.categoryUpdates.listen(_applyCategories);
    }
  }

  void _applyCategories(List<LiveCategory> categories) {
    if (isClosed) return;
    _hasLoadedOnce = true;
    pageError.value = false;
    pageEmpty.value = categories.isEmpty;
    list.assignAll(categories.map(AppLiveCategory.fromLiveCategory));
  }

  @override
  Future<List<AppLiveCategory>> getData(int page, int pageSize) async {
    final result = await site.liveSite.getCategores();
    if (site.id == Constant.kBiliBili) categoryImages.rememberBilibili(result);
    _hasLoadedOnce = true;
    return result.map((e) => AppLiveCategory.fromLiveCategory(e)).toList();
  }

  @override
  bool hasMoreForPage({
    required List<AppLiveCategory> items,
    required int page,
    required int pageSize,
  }) {
    return false;
  }

  @override
  Future refreshData() async {
    final provider = site.liveSite;
    if (!_hasLoadedOnce || provider is! RefreshableCategories) {
      return super.refreshData();
    }
    if (loadding) return;
    try {
      loadding = true;
      _applyCategories(await provider.refreshCategories());
    } catch (error) {
      handleError(error, showPageError: list.isEmpty);
    } finally {
      loadding = false;
      pageLoadding.value = false;
    }
  }

  @override
  void onClose() {
    _categoryUpdates?.cancel();
    super.onClose();
  }
}

class AppLiveCategory extends LiveCategory {
  var showAll = false.obs;
  AppLiveCategory({
    required super.id,
    required super.name,
    required super.children,
    super.pic,
  }) {
    showAll.value = children.length < 19;
  }

  List<LiveSubCategory> get take15 => children.take(15).toList();

  factory AppLiveCategory.fromLiveCategory(LiveCategory item) {
    return AppLiveCategory(
      children: item.children,
      id: item.id,
      name: item.name,
      pic: item.pic,
    );
  }
}
