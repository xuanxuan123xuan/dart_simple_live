import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/category/category_controller.dart';
import 'package:simple_live_app/modules/home/home_controller.dart';
import 'package:simple_live_app/modules/search/search_aggregate_controller.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

const _first = Constant.kDouyu;
const _second = Constant.kBiliBili;
const _third = Constant.kHuya;

void main() {
  late _Storage storage;
  late AppSettingsController settings;
  late Map<String, Site> originalSites;
  late Map<String, _BrowseSite> providers;

  setUp(() {
    Get.testMode = true;
    storage = Get.put<LocalStorageService>(_Storage()) as _Storage;
    settings = Get.put<AppSettingsController>(_Settings());
    originalSites = Map.of(Sites.allSites);
    providers = {
      for (final id in [_first, _second, _third]) id: _BrowseSite(),
    };
    for (final entry in providers.entries) {
      final site = originalSites[entry.key]!;
      Sites.allSites[entry.key] = Site(
        id: site.id,
        name: site.name,
        logo: site.logo,
        liveSite: entry.value,
      );
    }
  });

  tearDown(() {
    Get.reset();
    Sites.allSites.addAll(originalSites);
  });

  test('all-hidden preferences keep the first tab and the full registry', () {
    storage.values['HiddenSiteIds'] = originalSites.keys.join(',');
    storage.values[LocalStorageService.kSiteSort] =
        ' $_second , retired, $_first, $_second';
    settings.initSiteSort();
    settings.initHiddenSiteIds();
    expect(Sites.visibleSites.single.id, _second);
    expect(Sites.supportSites.map((site) => site.id).take(2), [_second, _first]);
    expect(Sites.supportSites.map((site) => site.id), unorderedEquals(originalSites.keys));
  });

  test('sorting persists and restores the full list', () {
    final controller = Get.put(IndexedSettingsController());
    final moved = settings.siteSort[1];
    controller.updateSiteSort(1, 0);
    settings.initSiteSort();
    expect(settings.siteSort.first, moved);
    expect(settings.siteSort, unorderedEquals(originalSites.keys));
  });

  for (final home in [true, false]) {
    testWidgets('all platforms remain reachable in ${home ? 'home' : 'category'}',
        (tester) async {
      final tabs = home ? Get.put(HomeController()).tabController
          : Get.put(CategoryController()).tabController;
      expect(tabs.length, originalSites.length);
      tabs.index = originalSites.length - 1;
      expect(tabs.index, Sites.supportSites.length - 1);
    });
  }

  test('aggregate search preserves the original platform scope', () async {
    final sites = Sites.supportSites.where((s) => providers.containsKey(s.id)).toList();
    final controller = Get.put(SearchAggregateController(sites: sites));
    settings.setSiteSort(settings.siteSort.reversed.toList());
    await controller.search('query', 0);
    expect(controller.result.value.sites.map((s) => s.site.id),
        sites.map((s) => s.id));
    expect(providers.values.every((p) => p.requests.length == 1), isTrue);
  });

  test('single-site search stays on its site when the ordering changes', () async {
    final controller = Get.put(SearchListController(Sites.allSites[_first]!));
    final pending = Completer<LiveSearchRoomResult>();
    providers[_first]!.pending = pending;
    final search = controller.search(query: 'query');
    settings.setSiteSort(settings.siteSort.reversed.toList());
    expect(providers[_first]!.requests.single.isCancelled, isFalse);
    pending.complete(_result('current'));
    await search;
    expect(controller.site.id, _first);
    expect(controller.list.cast<LiveRoomItem>().map((item) => item.roomId), ['current']);
  });
}

class _Storage extends LocalStorageService {
  final values = <Object, Object?>{};

  @override
  T getValue<T>(dynamic key, T defaultValue) =>
      (values[key] ?? defaultValue) as T;

  @override
  Future<void> setValue<T>(dynamic key, T value) async {
    values[key as Object] = value;
  }
}

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {
    initSiteSort();
    initHiddenSiteIds();
    glassMode.value = AppGlassMode.off;
  }
}

LiveSearchRoomResult _result(String id) => LiveSearchRoomResult(
      hasMore: false,
      items: [
        for (var i = 0; i < 2; i++)
          LiveRoomItem(roomId: id, title: id, cover: '', userName: ''),
      ],
    );

class _BrowseSite extends LiveSite {
  Completer<LiveSearchRoomResult>? pending;
  final requests = <CoreCancellation>[];

  @override
  Future<LiveSearchRoomResult> searchRooms(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async {
    requests.add(cancellation!);
    final request = pending;
    if (request != null) return request.future;
    return _result('current');
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async =>
      LiveCategoryResult(hasMore: false, items: []);

  @override
  Future<List<LiveCategory>> getCategores() async => [];
}
