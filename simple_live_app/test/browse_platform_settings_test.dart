import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/category/category_controller.dart';
import 'package:simple_live_app/modules/category/category_page.dart';
import 'package:simple_live_app/modules/home/home_controller.dart';
import 'package:simple_live_app/modules/home/home_page.dart';
import 'package:simple_live_app/modules/search/search_aggregate_controller.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/widgets/glass/site_glass_tab_bar.dart';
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

  void loadThreeVisibleSites() {
    storage.values[LocalStorageService.kSiteSort] = '$_first,$_second,$_third';
    storage.values[LocalStorageService.kHiddenSiteIds] =
        originalSites.keys.where((id) => !providers.containsKey(id)).join(',');
    settings.initSiteSort();
    settings.initHiddenSiteIds();
  }

  test('loads legacy ordering and keeps a visible platform in corrupt settings',
      () {
    storage.values[LocalStorageService.kSiteSort] =
        ' $_second , retired, $_first, $_second';
    settings.initSiteSort();
    settings.initHiddenSiteIds();
    expect(
        Sites.visibleSites.map((site) => site.id).take(2), [_second, _first]);
    expect(Sites.visibleSites, hasLength(originalSites.length));

    storage.values[LocalStorageService.kHiddenSiteIds] =
        '${originalSites.keys.join(',')},retired';
    settings.initHiddenSiteIds();
    expect(Sites.visibleSites.map((site) => site.id), [_second]);
    expect(settings.setSiteVisible(_second, false), isFalse);
    expect(settings.setSiteVisible(_first, true), isTrue);
    settings.initHiddenSiteIds();
    expect(Sites.visibleSites.map((site) => site.id), [_second, _first]);
  });

  testWidgets('settings shows all platforms and guards the last visible switch',
      (tester) async {
    loadThreeVisibleSites();
    final controller = Get.put(IndexedSettingsController());
    await tester.pumpWidget(const GetMaterialApp(home: IndexedSettingsPage()));
    final platformList = find.byWidgetPredicate(
      (widget) =>
          widget is ReorderableListView && !widget.buildDefaultDragHandles,
    );
    final reorderable = tester.widget<ReorderableListView>(platformList);
    reorderable.onReorder(1, 0);
    await tester.pumpAndSettle();
    expect(controller.siteSort.first, _second);
    expect(storage.values[LocalStorageService.kSiteSort], startsWith(_second));

    final switchFinder = find.descendant(
      of: find.byKey(const ValueKey(_second)),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(switchFinder);
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(settings.hiddenSiteIds.value, contains(_second));
    expect(settings.setSiteVisible(_third, false), isTrue);
    await tester.pumpAndSettle();
    final last = find.descendant(
      of: find.byKey(const ValueKey(_first)),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(last).onChanged, isNull);
  });

  for (final showHome in [true, false]) {
    testWidgets(
        '${showHome ? 'home' : 'category'} keeps and replaces selection by site ID',
        (tester) async {
      loadThreeVisibleSites();
      final controller =
          showHome ? Get.put(HomeController()) : Get.put(CategoryController());
      await tester.pumpWidget(GetMaterialApp(
        home: showHome ? const HomePage() : const CategoryPage(),
      ));
      await tester.pumpAndSettle();

      TabBarView content() =>
          tester.widget<TabBarView>(find.byType(TabBarView));
      SiteGlassTabBar selector() =>
          tester.widget<SiteGlassTabBar>(find.byType(SiteGlassTabBar));

      controller.tabController.animateTo(1);
      await tester.pumpAndSettle();
      settings.setSiteSort([_third, _first, _second]);
      await tester.pumpAndSettle();
      expect(
          selector().sites!.map((site) => site.id), [_third, _first, _second]);
      expect(content().controller, same(selector().controller));
      expect(content().controller!.index, 2);
      expect(find.byKey(const ValueKey(_second)).hitTestable(), findsOneWidget);

      expect(settings.setSiteVisible(_second, false), isTrue);
      await tester.pumpAndSettle();
      expect(selector().sites!.map((site) => site.id), [_third, _first]);
      expect(content().controller!.index, 0);
      expect(find.byKey(const ValueKey(_third)).hitTestable(), findsOneWidget);

      expect(settings.setSiteVisible(_third, false), isTrue);
      expect(settings.setSiteVisible(_first, false), isFalse);
      expect(settings.setSiteVisible(_second, true), isTrue);
      await tester.pumpAndSettle();
      expect(selector().sites!.map((site) => site.id), [_first, _second]);
      expect(content().children.map((child) => child.key),
          [const ValueKey(_first), const ValueKey(_second)]);
      expect(content().controller!.index, 0);
      expect(tester.takeException(), isNull);
    });
  }

  test('aggregate refreshes the query in visible order and cancels old results',
      () async {
    loadThreeVisibleSites();
    final pending = Completer<LiveSearchRoomResult>();
    providers[_first]!.pending = pending;
    final controller = Get.put(SearchAggregateController());
    final oldSearch = controller.search('query', 0);

    settings.setSiteSort([_third, _second, _first]);
    expect(settings.setSiteVisible(_first, false), isTrue);
    await oldSearch;
    await Future<void>.delayed(Duration.zero);

    final sites = controller.result.value.sites;
    expect(sites.map((state) => state.site.id), [_third, _second]);
    expect(sites.map((state) => state.items.length), [1, 1]);
    expect(providers[_first]!.requests.single.isCancelled, isTrue);
    pending.complete(_result('stale'));
    await Future<void>.delayed(Duration.zero);
    expect(controller.result.value.sites, orderedEquals(sites));

    settings.setSiteVisible(_first, true);
    await Future<void>.delayed(Duration.zero);
    expect(controller.result.value.sites.map((state) => state.site.id),
        [_third, _second, _first]);
  });

  test('single-site search keeps a visible site and reloads when it is hidden',
      () async {
    loadThreeVisibleSites();
    final pending = Completer<LiveSearchRoomResult>();
    providers[_first]!.pending = pending;
    final controller = Get.put(SearchListController(
      Sites.allSites[_first]!,
      followPlatformSettings: true,
    ));
    final oldSearch = controller.search(query: 'query');
    settings.setSiteSort([_third, _second, _first]);
    expect(controller.site.id, _first);
    expect(providers[_first]!.requests.single.isCancelled, isFalse);

    settings.setSiteVisible(_first, false);
    await Future<void>.delayed(Duration.zero);
    expect(controller.site.id, _third);
    expect(controller.keyword, 'query');
    expect(providers[_first]!.requests.single.isCancelled, isTrue);

    pending.complete(_result('stale'));
    await oldSearch;
    expect(controller.list.cast<LiveRoomItem>().map((item) => item.roomId),
        ['current']);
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
