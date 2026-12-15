import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_contribution_rank_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_tab_bar.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  tearDown(Get.reset);

  test('Huya rejects stale requests after fast switches and room changes',
      () async {
    final settings = Get.put<AppSettingsController>(_Settings());
    final provider = _DelayedHuya();
    final controller = LiveRoomController(
      pSite: Site(id: Constant.kHuya, name: '虎牙', logo: '', liveSite: provider),
      pRoomId: 'room',
    )..detail.value = LiveRoomDetail(
        roomId: 'room',
        title: '',
        cover: '',
        userName: '',
        userAvatar: '',
        online: 1,
        status: true,
        url: '',
      );
    settings.contributionRankEnable.value = false;
    await controller.fetchContributionRank(forceRefresh: true);
    expect(provider.calls, isEmpty);
    settings.contributionRankEnable.value = true;
    final first = controller.fetchContributionRank();
    final fans = controller.selectHuyaRank(HuyaRankType.fans);
    final latest = controller.selectHuyaRank(HuyaRankType.interaction);
    expect(provider.calls, [
      HuyaRankType.interaction,
      HuyaRankType.fans,
      HuyaRankType.interaction,
    ]);
    provider.results[0].complete(_items());
    await first;
    expect(controller.contributionRankLoading.value, isTrue);
    expect(controller.contributionRanks, isEmpty);
    provider.results[2].complete(_items().take(1).toList());
    await latest;
    provider.results[1].complete(_items());
    await fans;
    expect(controller.contributionRanks, hasLength(1));
    expect(controller.contributionRankLoading.value, isFalse);
    final previousRoom = controller.fetchContributionRank(forceRefresh: true);
    controller.rxRoomId.value = 'next';
    provider.results.last.complete(_items());
    await previousRoom;
    expect(controller.contributionRanks, hasLength(1));
  });

  Future<void> show(WidgetTester tester, _RankController controller,
      {double width = 272}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          height: 480,
          child: LiveContributionRankPanel(controller: controller),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('rank badges size to their text and wrap inside narrow rows',
      (tester) async {
    final controller = _RankController(Constant.kHuya);
    controller.contributionRanks.assignAll([
      LiveContributionRankItem(
        rank: 4,
        userName: '用户4',
        avatar: '',
        scoreText: '100',
        userLevelText: 'Lv.30',
        fansName: 'SU神',
        fansLevel: 26,
      ),
    ]);

    Rect badge(String label) {
      final text = find.text(label);
      final background = find
          .ancestor(
            of: text,
            matching: find.byType(DecoratedBox),
          )
          .first;
      final box = tester.getRect(background);
      final bounds = tester.getRect(text);
      expect(box.right - bounds.right, closeTo(8, 0.01));
      expect(box.bottom - bounds.bottom, closeTo(4, 0.01));
      expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
          isFalse);
      return box;
    }

    await show(tester, controller, width: 360);
    final level = badge('Lv.30');
    final fans = badge('SU神 Lv.26');
    expect(fans.width, greaterThan(level.width));
    expect(fans.height, level.height);

    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, controller);
    expect(badge('SU神 Lv.26').height, greaterThan(badge('Lv.30').height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Huya keeps the interaction filter and a plain VIP list',
      (tester) async {
    final controller = _RankController(Constant.kHuya);
    await show(tester, controller);
    expect(find.text('近 7 天互动值 · 12 人'), findsOneWidget);
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高互动'));
    await tester.pumpAndSettle();
    expect(find.text('用户4'), findsOneWidget);
    expect(find.text('用户5'), findsNothing);
    await tester.tap(find.text('贵宾'));
    await tester.pumpAndSettle();
    expect(controller.huyaRankType.value, HuyaRankType.vip);
    expect(find.text('贵宾名单 · 12 人'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('#1'), findsNothing);
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Bilibili shows the compact podium and filters by badge and score',
      (tester) async {
    final controller = _RankController(Constant.kBiliBili);
    await show(tester, controller);
    expect(find.byType(LiveRoomTabBar), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('贡献值 · 12 人'), findsOneWidget);
    expect(tester.getTopLeft(find.text('#1')).dx,
        greaterThan(tester.getTopLeft(find.text('#2')).dx));
    expect(tester.getTopLeft(find.text('#1')).dx,
        lessThan(tester.getTopLeft(find.text('#3')).dx));
    await tester.tap(find.text('粉丝牌'));
    await tester.pumpAndSettle();
    expect(find.text('贡献值 · 2 人'), findsOneWidget);
    expect(find.text('用户1'), findsNothing);
    expect(find.text('用户2'), findsOneWidget);
    expect(find.text('#2'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(find.text('贡献值 · 4 人'), findsOneWidget);
    expect(find.text('用户4'), findsOneWidget);
    expect(find.text('用户5'), findsNothing);
    expect(controller.refreshes, 0);
    await tester.tap(find.byTooltip('刷新榜单'));
    await tester.pumpAndSettle();
    expect(controller.refreshes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Douyin falls back when refresh removes scores and badges',
      (tester) async {
    final controller = _RankController(Constant.kDouyin);
    await show(tester, controller);
    await tester.tap(find.text('高贡献'));
    await tester.pumpAndSettle();
    controller.contributionRanks.assignAll(_items(scores: false));
    await tester.pumpAndSettle();
    expect(find.text('高贡献'), findsNothing);
    expect(find.text('粉丝牌'), findsOneWidget);
    expect(find.text('暂未提供贡献值 · 12 人'), findsOneWidget);
    expect(find.byIcon(Icons.emoji_events), findsOneWidget);
    controller.contributionRanks
        .assignAll(_items(scores: false, badges: false));
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomTabBar), findsNothing);
    expect(find.text('用户1'), findsOneWidget);
    controller.contributionRanks.assignAll(_items());
    await tester.pumpAndSettle();
    expect(find.text('贡献值 · 12 人'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 340));
    await tester.pumpAndSettle();
    expect(controller.refreshes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Douyu uses intimacy, supports top ten and resets on room change',
      (tester) async {
    final controller = _RankController(Constant.kDouyu);
    await show(tester, controller);
    expect(find.text('亲密'), findsOneWidget);
    expect(find.text('粉丝牌'), findsNothing);
    expect(find.text('亲密度 · 12 人'), findsOneWidget);
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('前十'));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, -800), 1200);
    await tester.pumpAndSettle();
    expect(find.text('用户10'), findsOneWidget);
    expect(find.text('用户11'), findsNothing);
    await tester.tap(find.text('高亲密'));
    await tester.pumpAndSettle();
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('亲密度 · 4 人'), findsOneWidget);
    controller.rxRoomId.value = 'next';
    await tester.pumpAndSettle();
    expect(find.text('亲密度 · 12 人'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

List<LiveContributionRankItem> _items(
        {bool scores = true, bool badges = true}) =>
    [
      for (var i = 1; i <= 12; i++)
        LiveContributionRankItem(
          rank: i,
          userName: '用户$i',
          avatar: '',
          scoreText: scores ? '${100000 - i}' : '',
          fansLevel: badges && i == 4 ? 30 : null,
          fansName: badges && (i == 2 || i == 4) ? '很长很长的粉丝团名称' : null,
        ),
    ];

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _DelayedHuya extends HuyaSite {
  final calls = <HuyaRankType>[];
  final results = <Completer<List<LiveContributionRankItem>>>[];

  @override
  Future<List<LiveContributionRankItem>> getContributionRank({
    required String roomId,
    LiveRoomDetail? detail,
    HuyaRankType type = HuyaRankType.interaction,
  }) {
    calls.add(type);
    final result = Completer<List<LiveContributionRankItem>>();
    results.add(result);
    return result.future;
  }
}

class _RankController extends Fake implements LiveRoomController {
  _RankController(String id)
      : site = Site(id: id, name: id, logo: '', liveSite: LiveSite()),
        contributionRanks = _items(badges: id != Constant.kDouyu).obs;

  @override
  final Site site;
  @override
  final rxRoomId = 'room'.obs;
  @override
  String get roomId => rxRoomId.value;
  @override
  final RxList<LiveContributionRankItem> contributionRanks;
  @override
  final contributionRankLoading = false.obs;
  @override
  final contributionRankError = Rx<String?>(null);
  @override
  final contributionRankUpdatedAt = Rx<DateTime?>(null);

  @override
  final huyaRankType = HuyaRankType.interaction.obs;

  @override
  Future<void> selectHuyaRank(HuyaRankType type) async {
    huyaRankType.value = type;
  }

  int refreshes = 0;
  @override
  Future<void> fetchContributionRank({bool forceRefresh = false}) async {
    if (forceRefresh) refreshes++;
  }
}
