import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/home/home_controller.dart';
import 'package:simple_live_app/modules/home/home_list_view.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/glass/site_glass_tab_bar.dart';
import 'package:simple_live_app/widgets/ios_scroll_edge.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

const double _homeTopBarCompactLeftInset = 12;
const double _homeTopBarSearchExtent = 56;
const double _homeTopBarSearchRightInset = 12;
const double _homeTopBarSelectorSearchGap = 8;

/// The transparent app bar shared by the home page's platform selector and
/// search action.
class HomeTopBar extends StatelessWidget implements PreferredSizeWidget {
  const HomeTopBar({
    required this.controller,
    required this.onSearch,
    this.iconOnly,
    this.sites,
    super.key,
  });

  final TabController controller;
  final VoidCallback onSearch;
  final bool? iconOnly;
  final List<Site>? sites;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  Widget _searchButton(BuildContext context) {
    return GlassSurface(
      role: GlassSurfaceRole.navigation,
      circular: true,
      liveBackdrop: true,
      fallbackBorder: true,
      showEdgeHighlight: false,
      child: IconButton(
        onPressed: onSearch,
        icon: const Icon(Icons.search),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveBar(
      native: ListenableBuilder(
        listenable: controller,
        builder: (_, __) => NativeTopBar(
          back: false,
          sites: sites ?? Sites.supportSites,
          tabs: controller,
          iconOnly: iconOnly,
          actions: [BarAction('搜索', 'magnifyingglass', onSearch)],
        ),
      ),
      fallback: _flutterBar(context),
    );
  }

  Widget _flutterBar(BuildContext context) {
    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      forceMaterialTransparency: true,
      // The circular search action fills the toolbar. Let its shadow fade outside.
      clipBehavior: Clip.none,
      title: null,
      flexibleSpace: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 600;
            const compactRightInset = _homeTopBarSearchExtent +
                _homeTopBarSearchRightInset +
                _homeTopBarSelectorSearchGap;
            return Padding(
              // Reserve the search action and an 8px visual gap so the
              // selector cannot reach the action on narrow phone windows.
              padding: compact
                  ? const EdgeInsets.only(
                      left: _homeTopBarCompactLeftInset,
                      right: compactRightInset,
                    )
                  : const EdgeInsets.symmetric(horizontal: 64),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: SiteGlassTabBar(
                    controller: controller,
                    iconOnly: iconOnly,
                    sites: sites,
                  ),
                ),
              ),
            );
          },
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: _homeTopBarSearchRightInset),
          child: SizedBox.square(
            key: const ValueKey<String>('home-top-search-action'),
            dimension: _homeTopBarSearchExtent,
            child: _searchButton(context),
          ),
        )
      ],
    );
  }
}

class HomePage extends GetView<HomeController> {
  const HomePage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return LiquidGlassScope(
      child: Obx(() {
        final tabs = controller.tabs;
        final scaffoldBackground = Theme.of(context).scaffoldBackgroundColor;
        return Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: true,
          appBar: HomeTopBar(
            controller: tabs.controller,
            onSearch: controller.toSearch,
            sites: tabs.sites,
          ),
          body: IosScrollEdge.sites(
            statusBarHeight: MediaQuery.paddingOf(context).top,
            child: GlassBackgroundSource(
              child: ColoredBox(
                color: scaffoldBackground,
                child: TabBarView(
                  controller: tabs.controller,
                  children: tabs.sites
                      .map(
                        (e) => HomeListView(
                          e.id,
                          key: ValueKey(e.id),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
