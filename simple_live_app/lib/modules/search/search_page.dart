import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/search/search_aggregate_controller.dart';
import 'package:simple_live_app/modules/search/search_aggregate_view.dart';
import 'package:simple_live_app/modules/search/search_toolbar.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/services/guide_service.dart';
import 'package:simple_live_app/services/live_room_link_parser.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({Key? key}) : super(key: key);

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final controller = Get.find<SearchAggregateController>();
  final linkParser = LiveRoomLinkParser();
  final guideKey = GlobalKey();
  late final TextEditingController searchController;
  late final RxInt searchMode;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    final initialKeyword = args is Map ? args["keyword"]?.toString() ?? "" : "";
    final initialMode = args is Map && args["searchMode"] is int
        ? args["searchMode"] as int
        : 0;
    searchController = TextEditingController(text: initialKeyword);
    searchMode = (initialMode == 1 ? 1 : 0).obs;
    if (args is Map && args['pasteLiveLink'] == true) {
      unawaited(_pasteLiveLink());
    }
    if (initialKeyword.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || controller.isClosed) {
          return;
        }
        unawaited(search());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final args = Get.arguments;
      if (args is Map &&
          args['guide'] == 'search' &&
          Get.isRegistered<GuideService>()) {
        final guide = Get.find<GuideService>();
        guide.startSearchGuide();
        guide.trackFocusRectFromKey(guideKey);
      }
    });
  }

  Future<void> _pasteLiveLink() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || searchController.text.isNotEmpty) return;
      final url = LiveRoomLinkParser.extractHttpUrl(data?.text ?? '');
      if (url.isNotEmpty) searchController.text = url;
    } on PlatformException {
      // The search field remains available for manual input.
    }
  }

  Future<void> search() async {
    if (!mounted || controller.isClosed) {
      return;
    }
    final input = searchController.text.trim();
    final extractedUrl = LiveRoomLinkParser.extractHttpUrl(input);
    if (extractedUrl.isNotEmpty) {
      FocusManager.instance.primaryFocus?.unfocus();
      final target = await linkParser.parse(extractedUrl);
      if (!mounted || controller.isClosed) {
        return;
      }
      if (target != null) {
        AppNavigator.toLiveRoomDetail(
          site: target.site,
          roomId: target.roomId,
          douyinSecUserId: target.douyinSecUserId,
          xiaohongshuHostId: target.xiaohongshuHostId,
        );
        return;
      }
      SmartDialog.showToast("无法识别此直播链接");
      return;
    }
    await controller.search(input, searchMode.value);
  }

  @override
  void dispose() {
    searchController.dispose();
    searchMode.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Keep search results on the normal page surface. Only the floating
      // search control needs glass; a transparent scaffold exposes the
      // app-wide decorative route gradient across the entire page.
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        forceMaterialTransparency: true,
        titleSpacing: 8,
        title: Obx(
          () => SearchToolbar(
            key: guideKey,
            controller: searchController,
            mode: searchMode.value,
            onModeChanged: (value) {
              searchMode.value = value;
              if (searchController.text.trim().isNotEmpty) {
                unawaited(search());
              }
            },
            onSearch: search,
          ),
        ),
      ),
      body: Obx(
        () => SearchAggregateView(
          result: controller.result.value,
          topClearance: MediaQuery.paddingOf(context).top + 68,
        ),
      ),
    );
  }
}
