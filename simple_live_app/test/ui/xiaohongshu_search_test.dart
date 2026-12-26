import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/search/search_aggregate_models.dart';
import 'package:simple_live_app/modules/search/search_aggregate_view.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/modules/search/search_list_view.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  final site = Sites.allSites[Constant.kXiaohongshu]!;
  tearDown(Get.reset);

  testWidgets(
      'single-site search retains link entry across keyword and mode changes',
      (tester) async {
    final controller = SearchListController(site);
    addTearDown(controller.onClose);
    await controller.search(query: 'one');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SearchListView(controller: controller, topClearance: 0)),
    ));
    expect(find.text('小红书直播搜索暂不可用'), findsOneWidget);
    await controller.search(query: 'two', mode: 1);
    await tester.pump();
    expect(find.text('小红书主播搜索暂不可用'), findsOneWidget);
    expect(find.textContaining('粘贴'), findsOneWidget);
    expect(find.textContaining('未找到'), findsNothing);
  });

  for (final metadata in [
    XiaohongshuDiscoveryClient.unavailableMetadata,
    const LiveSearchMetadata.fromHasMore(false),
  ]) {
    testWidgets('aggregate handles empty response from ${metadata.origin}',
        (tester) async {
      final result = SearchAggregateResult(
        query: const SearchAggregateQuery(keyword: 'x', searchMode: 0),
        sites: [SearchAggregateSiteState.data(site, [], metadata)],
      );
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
            body: SearchAggregateView(result: result, topClearance: 0)),
      ));
      expect(
          find.text(metadata.origin == SearchOrigin.native
              ? '未找到相关直播间'
              : '小红书直播搜索暂不可用'),
          findsOneWidget);
      expect(find.textContaining('粘贴'), findsOneWidget);
    });
  }
}
