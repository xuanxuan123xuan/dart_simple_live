import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/live_room/live_room_category_recommendation.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_contribution_rank_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_quick_access_panel.dart';
import 'package:simple_live_app/services/live_link_health_models.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  tearDown(Get.reset);

  group('全屏快捷入口', () {
    setUp(() => Get.testMode = true);
    tearDown(Utils.debugResetRightDialog);

    Future<void> open(WidgetTester tester, _PanelController controller,
        {bool diagnostics = false}) async {
      await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
      showQuickAccess(controller, openDiagnostics: diagnostics);
      await tester.pumpAndSettle();
    }

    testWidgets('五项共用原侧栏，返回到入口，遮罩直接关闭', (tester) async {
      final controller = _PanelController()
        ..keys = Constant.allLiveRoomQuickAccess.keys.toList()
        ..ready.value = true;
      await open(tester, controller);
      final panel = find.byType(LiveRoomQuickAccessPanel);
      final route = ModalRoute.of(tester.element(panel))!;
      final bounds = tester.getRect(panel);
      final arrow = find.byIcon(Icons.arrow_back);
      final heading = find.byKey(const ValueKey('quick_access_title'));
      final arrowBounds = tester.getRect(arrow);
      final titleOrigin = tester.getTopLeft(heading);
      final titleStyle = tester.widget<Text>(heading).style;
      expect(titleStyle?.fontSize, 16);
      expect(titleStyle?.fontWeight, FontWeight.w600);

      void checkHeader(String expected) {
        expect(tester.getRect(arrow), arrowBounds);
        expect(tester.getTopLeft(heading), titleOrigin);
        final text = tester.widget<Text>(heading);
        expect(text.data, expected);
        expect(text.style, titleStyle);
      }

      for (final key in controller.keys) {
        final title = controller.quickAccessTitle(key);
        await tester.tap(find.text(title));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        checkHeader(title);
        await tester.pumpAndSettle();
        checkHeader(title);
        expect(ModalRoute.of(tester.element(panel)), same(route));
        expect(route.isCurrent, isTrue);
        expect(tester.getRect(panel), bounds);
        expect(find.text(title), findsOneWidget);
        expect(find.text('快捷入口'), findsNothing);
        if (key == 'contribution_rank') {
          expect(find.byType(LiveContributionRankPanel), findsOneWidget);
          expect(controller.rankRequests, 1);
        } else if (key == 'network_diagnostics') {
          expect(find.byTooltip('重新测试'), findsOneWidget);
        } else {
          expect(find.text('选择 $key'), findsOneWidget);
        }
        await tester.tap(find.byTooltip('返回快捷入口'));
        await tester.pumpAndSettle();
        checkHeader('快捷入口');
      }
      expect(controller.prepareCalls, 1);
      expect(controller.previewEnabled, isTrue);
      await tester.tap(find.text('观看历史'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 1050));
      await tester.tapAt(const Offset(30, 30));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(controller.fullScreenState.value, isTrue);
    });

    testWidgets('单项推荐等待分区，同房间复用列表，切房后重新加载，选房关闭侧栏', (tester) async {
      final controller = _PanelController();
      await open(tester, controller);
      expect(find.byTooltip('返回快捷入口'), findsOneWidget);
      expect(find.text('正在识别直播间分区'), findsOneWidget);
      expect(controller.recommendationLists, 0);
      controller.ready.value = true;
      await tester.pumpAndSettle();
      controller.rxRoomId.refresh();
      await tester.pumpAndSettle();
      expect(controller.recommendationLists, 1);
      controller.rxRoomId.value = 'next';
      await tester.pumpAndSettle();
      expect(controller.recommendationLists, 2);
      await tester.tap(find.text('选择 recommendation'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveRoomQuickAccessPanel), findsNothing);
      expect(controller.fullScreenState.value, isTrue);
    });

    testWidgets('仅启用历史可直达并返回入口，系统返回关闭整个面板', (tester) async {
      final controller = _PanelController()..keys = ['history'];
      await open(tester, controller);
      expect(find.text('选择 history'), findsOneWidget);
      await tester.tap(find.byTooltip('返回快捷入口'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('观看历史'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LiveRoomQuickAccessPanel), findsNothing);
    });

    testWidgets('设置直达诊断时只提供关闭', (tester) async {
      final controller = _PanelController();
      await open(tester, controller, diagnostics: true);
      expect(find.byTooltip('返回快捷入口'), findsNothing);
      expect(controller.prepareCalls, 0);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveRoomQuickAccessPanel), findsNothing);
    });
  });

  testWidgets('非全屏模式保留单项历史的原有打开方式', (tester) async {
    final controller = _PanelController()
      ..fullScreenState.value = false
      ..keys = ['history'];
    showQuickAccess(controller);
    expect(controller.historyPageCalls, 1);
    expect(find.byType(LiveRoomQuickAccessPanel), findsNothing);
  });

  for (final size in [const Size(390, 700), const Size(1280, 720)]) {
    testWidgets('recommendation reacts to resolution at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = _PanelController();
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LiveRoomQuickAccessPanel(
          controller: controller,
          onOpenItem: opened.add,
          onClose: () {},
        )),
      ));
      expect(controller.prepareCalls, 1);
      expect(find.text('正在识别直播间分区'), findsOneWidget);
      var tile = tester.widget<ListTile>(find.widgetWithText(ListTile, '同类推荐'));
      expect(tile.enabled, isFalse);
      controller.ready.value = true;
      controller.subtitle.value = '抖音直播 / 绝地求生';
      await tester.pump();
      tile = tester.widget<ListTile>(find.widgetWithText(ListTile, '同类推荐'));
      expect(tile.enabled, isTrue);
      await tester.tap(find.text('同类推荐'));
      expect(opened, ['recommendation']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('unavailable remains disabled and a reopened panel retries',
      (tester) async {
    final controller = _PanelController();
    Future<void> show() => tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: LiveRoomQuickAccessPanel(
            controller: controller,
            onOpenItem: (_) => fail('Unavailable recommendation must not open'),
            onClose: () {},
          )),
        ));
    await show();
    controller.subtitle.value = '无法匹配当前分区，暂不提供同类推荐';
    await tester.pump();
    expect(find.text('无法匹配当前分区，暂不提供同类推荐'), findsOneWidget);
    await tester.tap(find.text('同类推荐'));
    expect(controller.prepareCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await show();
    expect(controller.prepareCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late room detail resolves an unmatched category without opening',
      (tester) async {
    final resolver = _UnmatchedDouyinSite();
    final controller = _RecommendationController(resolver);
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LiveRoomQuickAccessPanel(
          controller: controller,
          onOpenItem: opened.add,
          onClose: () {},
        ),
      ),
    ));
    expect(find.text('正在读取直播间分区标签'), findsOneWidget);
    expect(resolver.lookups, 0);

    controller.detail.value = LiveRoomDetail(
      roomId: 'room',
      title: '直播间',
      cover: '',
      userName: '主播',
      userAvatar: '',
      online: 0,
      status: true,
      url: '',
      categoryId: 'unknown',
      danmakuData: null,
      data: null,
    );
    await tester.pumpAndSettle();

    expect(resolver.lookups, 1);
    expect(find.text('无法匹配当前分区，暂不提供同类推荐'), findsOneWidget);
    final tile = find.widgetWithText(ListTile, '同类推荐');
    expect(tester.widget<ListTile>(tile).enabled, isFalse);
    await tester.tap(tile);
    expect(opened, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opening quick access without recommendations does no lookup',
      (tester) async {
    final controller = _PanelController()..keys = [];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LiveRoomQuickAccessPanel(
      controller: controller,
      onOpenItem: (_) {},
      onClose: () {},
    ))));
    expect(controller.prepareCalls, 0);
    expect(find.text('没有已启用的快捷入口'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _PanelController extends Fake implements LiveRoomController {
  final ready = false.obs;
  final subtitle = '正在识别直播间分区'.obs;
  int prepareCalls = 0;
  List<String> keys = ['recommendation'];
  @override
  final Rx<LiveRoomDetail?> detail = Rx<LiveRoomDetail?>(null);
  @override
  final Rx<Site> rxSite =
      Site(id: 'douyin', name: '抖音直播', logo: '', liveSite: LiveSite()).obs;
  @override
  final Rx<String> rxRoomId = 'room'.obs;
  @override
  List<String> get enabledQuickAccessKeys => keys;
  @override
  bool get hasCategoryRecommendation => ready.value;
  @override
  LiveRoomCategoryRequestKey get currentRecommendationKey =>
      LiveRoomCategoryRequestKey.forRoom(
        loadGeneration: 1,
        platformId: site.id,
        roomId: roomId,
        detail: detail.value,
      );
  @override
  String quickAccessTitle(String key) =>
      Constant.allLiveRoomQuickAccess[key]!.title;
  @override
  String quickAccessSubtitle(String key) =>
      key == 'recommendation' ? subtitle.value : '';
  @override
  bool shouldPrepareCategoryRecommendation() => false;
  @override
  Future<LiveSubCategory?> prepareCategoryRecommendation() async {
    prepareCalls++;
    return null;
  }

  @override
  final fullScreenState = true.obs;
  @override
  bool get useBottomSheetPlayerMenus => false;
  @override
  Site get site => rxSite.value;
  @override
  String get roomId => rxRoomId.value;

  bool previewEnabled = false;
  int recommendationLists = 0;
  int historyPageCalls = 0;
  @override
  void openHistoryPage() => historyPageCalls++;

  @override
  Widget buildFollowUserSelection({
    required VoidCallback onClose,
    ScrollController? scrollController,
    ValueChanged<FollowUser>? onSelected,
    bool liveOnly = false,
    bool enableHoldPreview = false,
    bool shrinkWrap = false,
  }) {
    previewEnabled = enableHoldPreview;
    return TextButton(onPressed: onClose, child: const Text('选择 follow'));
  }

  @override
  Widget buildHistorySelection({
    required VoidCallback onClose,
    ScrollController? scrollController,
    void Function(History, Site)? onSelected,
  }) =>
      TextButton(onPressed: onClose, child: const Text('选择 history'));

  @override
  Widget buildCategoryRecommendationSelection({
    required VoidCallback onClose,
    ScrollController? scrollController,
  }) {
    recommendationLists++;
    return TextButton(
        onPressed: onClose, child: const Text('选择 recommendation'));
  }

  int rankRequests = 0;
  @override
  final contributionRanks = <LiveContributionRankItem>[].obs;
  @override
  final contributionRankLoading = false.obs;
  @override
  final contributionRankError = Rx<String?>(null);
  @override
  final contributionRankUpdatedAt = Rx<DateTime?>(null);
  @override
  Future<void> fetchContributionRank({bool forceRefresh = false}) async {
    if (forceRefresh) rankRequests++;
  }

  @override
  String get currentNetworkDiagnosePlaybackUrl => '';
  @override
  Future<List<MapEntry<String, String>>> readPlaybackDiagnosticRows() async =>
      [];
  @override
  LiveLinkHealthSnapshot? get currentLiveLinkHealthSnapshot => null;
}

class _RecommendationController extends LiveRoomController {
  _RecommendationController(DouyinSite liveSite)
      : super(
          pSite: Site(id: 'douyin', name: '抖音直播', logo: '', liveSite: liveSite),
          pRoomId: 'room',
        );

  @override
  List<String> get enabledQuickAccessKeys => ['recommendation'];
}

class _UnmatchedDouyinSite extends DouyinSite {
  int lookups = 0;

  @override
  LiveDanmaku getDanmaku() => LiveDanmaku();

  @override
  Future<LiveSubCategory?> resolveRoomCategory(LiveRoomDetail detail) async {
    lookups++;
    return null;
  }
}
