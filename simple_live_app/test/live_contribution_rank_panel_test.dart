import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_contribution_rank_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_tab_bar.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  tearDown(Get.reset);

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

  testWidgets('Huya shows the full interaction ranking and a plain VIP list',
      (tester) async {
    final controller = _RankController(Constant.kHuya);
    await show(tester, controller);
    expect(find.text('近 7 天互动值 · 12 人'), findsOneWidget);
    expect(find.byTooltip('筛选榜单'), findsNothing);
    expect(find.text('高互动'), findsNothing);
    await tester.tap(find.text('贵宾'));
    await tester.pumpAndSettle();
    expect(controller.huyaRankType.value, HuyaRankType.vip);
    expect(find.text('贵宾名单 · 12 人'), findsOneWidget);
    expect(find.byTooltip('筛选榜单'), findsNothing);
    expect(find.text('#1'), findsNothing);
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bilibili keeps original ranks when filtering by badge',
      (tester) async {
    final controller = _RankController(Constant.kBiliBili);
    await show(tester, controller);
    expect(find.byType(LiveRoomTabBar), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('贡献值 · 12 人'), findsOneWidget);
    expect(find.byTooltip('筛选榜单'), findsNothing);
    expect(find.text('高贡献'), findsNothing);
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
    expect(controller.refreshes, 0);
    await tester.tap(find.byTooltip('刷新榜单'));
    await tester.pumpAndSettle();
    expect(controller.refreshes, 1);
    controller.rxRoomId.value = 'next';
    await tester.pumpAndSettle();
    expect(find.text('贡献值 · 12 人'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Douyin hides the badge filter when it cannot narrow the list',
      (tester) async {
    final controller = _RankController(Constant.kDouyin);
    await show(tester, controller);
    expect(find.text('高贡献'), findsNothing);
    controller.contributionRanks.assignAll(_items(scores: false));
    await tester.pumpAndSettle();
    expect(find.text('高贡献'), findsNothing);
    expect(find.text('粉丝牌'), findsOneWidget);
    expect(find.text('暂未提供贡献值 · 12 人'), findsOneWidget);
    expect(find.byIcon(Icons.emoji_events), findsOneWidget);
    await tester.tap(find.text('粉丝牌'));
    await tester.pumpAndSettle();
    expect(find.text('暂未提供贡献值 · 2 人'), findsOneWidget);
    controller.contributionRanks.assignAll(_items(allBadges: true));
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomTabBar), findsNothing);
    expect(find.text('贡献值 · 12 人'), findsOneWidget);
    controller.contributionRanks
        .assignAll(_items(scores: false, badges: false));
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomTabBar), findsNothing);
    expect(find.text('用户1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Douyu shows one complete intimacy list without rank filters',
      (tester) async {
    final controller = _RankController(Constant.kDouyu);
    await show(tester, controller);
    expect(find.byType(LiveRoomTabBar), findsNothing);
    expect(find.byTooltip('筛选榜单'), findsNothing);
    expect(find.text('高亲密'), findsNothing);
    expect(find.text('亲密度 · 12 人'), findsOneWidget);
    await tester.fling(find.byType(ListView), const Offset(0, -800), 1200);
    await tester.pumpAndSettle();
    expect(find.text('用户12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

List<LiveContributionRankItem> _items(
        {bool scores = true, bool badges = true, bool allBadges = false}) =>
    [
      for (var i = 1; i <= 12; i++)
        LiveContributionRankItem(
          rank: i,
          userName: '用户$i',
          avatar: '',
          scoreText: scores ? '${100000 - i}' : '',
          fansLevel: allBadges || (badges && i == 4) ? 30 : null,
          fansName: badges && (i == 2 || i == 4) ? '很长很长的粉丝团名称' : null,
        ),
    ];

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
