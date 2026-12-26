import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/modules/category/category_list_view.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_controller.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_page.dart';
import 'package:simple_live_app/modules/search/search_aggregate_controller.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/modules/search/search_list_view.dart';
import 'package:simple_live_app/modules/search/search_page.dart';
import 'package:simple_live_app/modules/search/search_site_page.dart';
import 'package:simple_live_app/routes/account_route_target.dart';
import 'package:simple_live_app/routes/app_pages.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/xiaohongshu_link_only_notice.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  tearDown(Get.reset);

  testWidgets(
      'single-site search keeps the query left aligned and opens modes below it',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final args = SearchSiteRouteArgs(
      site: _site(Constant.kXiaohongshu, XiaohongshuSite()),
      keyword: 'test',
      searchMode: 0,
      scopeId: 'search-toolbar',
    );
    final controller = Get.put(
      SearchListController(args.site, keyword: args.keyword),
      tag: args.scopeId,
    );
    await tester.pumpWidget(GetMaterialApp(home: SearchSitePage(args: args)));
    await tester.pumpAndSettle();

    final centerY = tester.getCenter(find.byIcon(Icons.search)).dy;
    final field = find.byType(EditableText);
    expect(tester.widget<EditableText>(field).textAlign, TextAlign.start);
    expect(tester.getCenter(field).dy, closeTo(centerY, 1));
    await tester.tap(find.text('房间'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byIcon(Icons.check_rounded)).dy,
        greaterThan(tester.getBottomLeft(field).dy));
    await tester.tap(find.text('主播'));
    await tester.pumpAndSettle();
    expect(controller.searchMode.value, 1);
    expect(controller.keyword, 'test');
    expect(tester.getCenter(field).dy, closeTo(centerY, 1));
  });

  testWidgets(
      'Xiaohongshu category offers link paste and retries signed discovery',
      (tester) async {
    final bridge = _DiscoveryBridge();
    final site = _site(
      Constant.kXiaohongshu,
      XiaohongshuSite()..discoveryRequestBridge = bridge,
    );
    final controller = Get.put(CategoryListController(site), tag: site.id);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '直播分享 https://xhslink.com/example'};
      }
      return null;
    });

    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(body: CategoryListView(site.id)),
      getPages: [
        AppPages.routes
            .singleWhere((route) => route.name == RoutePath.kCategoryDetail),
        GetPage(
          name: RoutePath.kSearch,
          page: () => const SearchPage(),
          binding: BindingsBuilder.put(
            () => SearchAggregateController(sites: [site]),
          ),
        ),
      ],
    ));
    await tester.pumpAndSettle();
    expect(controller.pageError.value, isTrue);
    expect(bridge.categoryRequests, 1);
    expect(find.text('小红书直播分类暂不可用'), findsOneWidget);

    await tester.tap(find.text('粘贴直播链接'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.textAlign, TextAlign.center);
    expect(field.controller!.text, 'https://xhslink.com/example');

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(bridge.categoryRequests, 2);
    expect(find.text('小红书直播分类暂不可用'), findsNothing);
    expect(find.text('游戏'), findsOneWidget);

    await tester.tap(find.text('游戏'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryDetailPage), findsOneWidget);
    expect(bridge.requestedCategories, ['12']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Xiaohongshu keyword search shows the Core limitation',
      (tester) async {
    final site = _site(Constant.kXiaohongshu, XiaohongshuSite());
    final controller = Get.put(SearchAggregateController(sites: [site]));
    await tester.pumpWidget(const GetMaterialApp(home: SearchPage()));
    await controller.search('游戏', 0);
    await tester.pumpAndSettle();
    expect(find.text('小红书直播关键词搜索暂不可用'), findsOneWidget);
    expect(find.text('查看更多'), findsNothing);
    expect(find.byType(XiaohongshuLinkOnlyNotice), findsNothing);
  });

  testWidgets('single-site Xiaohongshu search shows unsupported keyword modes',
      (tester) async {
    final controller = Get.put(SearchListController(
      _site(Constant.kXiaohongshu, XiaohongshuSite()),
    ));
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: SearchListView(controller: controller, topClearance: 0),
      ),
    ));

    for (final mode in [0, 1]) {
      await controller.search(query: '游戏', mode: mode);
      await tester.pumpAndSettle();
      expect(find.text('小红书直播关键词搜索暂不可用'), findsOneWidget);
      expect(find.text('分页信息不可用，已停止自动加载'), findsNothing);
      expect(find.byType(XiaohongshuLinkOnlyNotice), findsNothing);
    }
  });

  for (final mode in [0, 1]) {
    testWidgets('Douyin search mode $mode opens the existing account setup',
        (tester) async {
      final controller = Get.put(SearchListController(
        _site(Constant.kDouyin, _AuthFailureSite()),
      ));
      Object? routeArguments;
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: SearchListView(controller: controller, topClearance: 0),
        ),
        getPages: [
          GetPage(
            name: RoutePath.kSettingsAccount,
            page: () {
              routeArguments = Get.arguments;
              return const Scaffold(body: Text('账号管理'));
            },
          ),
        ],
      ));
      await controller.search(query: 'query', mode: mode);
      await tester.pumpAndSettle();

      await tester.tap(find.text('配置抖音账号'));
      await tester.pumpAndSettle();
      expect(routeArguments, AccountRouteTarget.douyinCookieConfig);
      expect(find.text('账号管理'), findsOneWidget);
    });
  }

  test(
      'category pages skip repeated rooms and retain the provider continuation',
      () async {
    final provider = _PagedCategorySite();
    final controller = CategoryDetailController(
      site: _site(Constant.kDouyu, provider),
      subCategory: LiveSubCategory(id: '1', name: '游戏', parentId: '0'),
      excludedRoomId: 'excluded',
    );
    await controller.loadData();
    await controller.loadData();
    expect(controller.canLoadMore.value, isTrue);
    expect(controller.list.map((room) => room.roomId), ['first']);

    await controller.loadData();
    expect(provider.pages, [1, 2, 3]);
    expect(controller.list.map((room) => room.roomId), ['first', 'last']);
    expect(controller.canLoadMore.value, isFalse);
  });
}

Site _site(String id, LiveSite provider) {
  final original = Sites.allSites[id]!;
  return Site(
      id: id, name: original.name, logo: original.logo, liveSite: provider);
}

class _DiscoveryBridge implements XiaohongshuDiscoveryRequestBridge {
  int categoryRequests = 0;
  final requestedCategories = <String>[];

  @override
  Future<dynamic> requestDiscovery({
    required String path,
    Map<String, dynamic> query = const {},
  }) async {
    if (path == XiaohongshuDiscoveryClient.categoryPath) {
      categoryRequests++;
      if (categoryRequests == 1) {
        return {'success': false};
      }
      return {
        'success': true,
        'data': {
          'categories': [
            {'id': 12, 'desc': '游戏'},
          ],
        },
      };
    }
    expect(path, XiaohongshuDiscoveryClient.squareFeedPath);
    requestedCategories.add(query['category'].toString());
    return {
      'success': true,
      'data': {'feeds': []},
    };
  }
}

class _AuthFailureSite extends LiveSite {
  @override
  Future<LiveSearchRoomResult> searchRooms(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async =>
      throw DouyinSearchAuthError(DouyinSearchAuthFailureReason.expired);

  @override
  Future<LiveSearchAnchorResult> searchAnchors(
    String keyword, {
    int page = 1,
    CoreCancellation? cancellation,
  }) async =>
      throw DouyinSearchAuthError(DouyinSearchAuthFailureReason.expired);
}

class _PagedCategorySite extends LiveSite {
  final pages = <int>[];

  @override
  Future<LiveCategoryResult> getCategoryRooms(
    LiveSubCategory category, {
    int page = 1,
  }) async {
    pages.add(page);
    return LiveCategoryResult(
      hasMore: page < 3,
      items: [
        for (final id in ['excluded', 'first', if (page == 3) 'last'])
          LiveRoomItem(roomId: id, title: id, cover: '', userName: ''),
      ],
    );
  }
}
