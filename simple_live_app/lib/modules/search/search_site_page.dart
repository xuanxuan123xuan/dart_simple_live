import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/modules/search/search_list_view.dart';
import 'package:simple_live_app/modules/search/search_toolbar.dart';
import 'package:simple_live_app/widgets/ios_scroll_edge.dart';

class SearchSiteRouteArgs {
  const SearchSiteRouteArgs({
    required this.site,
    required this.keyword,
    required this.searchMode,
    required this.scopeId,
  });

  factory SearchSiteRouteArgs.from(Object? raw) {
    if (raw is SearchSiteRouteArgs) {
      return raw;
    }
    if (raw is! Map) {
      throw ArgumentError('Missing single-site search arguments.');
    }

    final siteId = raw["siteId"]?.toString();
    final site = Sites.allSites[siteId];
    if (site == null) {
      throw ArgumentError.value(siteId, 'siteId', 'Unknown search site.');
    }
    final mode = raw["searchMode"] == 1 ? 1 : 0;
    final scopeId = raw["scopeId"]?.toString();
    return SearchSiteRouteArgs(
      site: site,
      keyword: raw["keyword"]?.toString().trim() ?? "",
      searchMode: mode,
      scopeId: scopeId?.isNotEmpty == true
          ? scopeId!
          : "site-${site.id}-${DateTime.now().microsecondsSinceEpoch}",
    );
  }

  final Site site;
  final String keyword;
  final int searchMode;
  final String scopeId;
}

class SearchSitePage extends StatelessWidget {
  const SearchSitePage({required this.args, Key? key}) : super(key: key);

  final SearchSiteRouteArgs args;

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<SearchListController>(tag: args.scopeId);
    return Scaffold(
      // Match the aggregate search page: the page stays neutral while the
      // pinned search control remains the only glass surface.
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Obx(
              () => SearchToolbar(
                controller: controller.searchController,
                mode: controller.searchMode.value,
                onModeChanged: (value) => controller.search(mode: value),
                onSearch: controller.search,
                site: args.site,
                trailing: Padding(
                  padding: AppStyle.edgeInsetsR12,
                  child: Image.asset(args.site.logo, width: 24),
                ),
              ),
            ),
          ),
        ),
      ),
      body: IosScrollEdge(
        child: Builder(
            builder: (bodyContext) => SearchListView(
                  controller: controller,
                  topClearance: MediaQuery.paddingOf(bodyContext).top + 12,
                )),
      ),
    );
  }
}
