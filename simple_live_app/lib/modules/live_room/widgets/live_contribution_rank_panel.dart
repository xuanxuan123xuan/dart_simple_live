import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_rank_switcher.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_scroll_fade.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_room_list.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_core/simple_live_core.dart';

class NativeLiveContributionRankPanel extends StatefulWidget {
  const NativeLiveContributionRankPanel({
    super.key,
    required this.controller,
    required this.onClose,
    this.onBack,
  });

  final LiveRoomController controller;
  final VoidCallback onClose;
  final VoidCallback? onBack;

  @override
  State<NativeLiveContributionRankPanel> createState() =>
      _NativeLiveContributionRankPanelState();
}

class _NativeLiveContributionRankPanelState
    extends State<NativeLiveContributionRankPanel> {
  bool _fansOnly = false;

  LiveRoomController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.fetchContributionRank(forceRefresh: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final isHuya = controller.site.id == Constant.kHuya;
      final isDouyu = controller.site.id == Constant.kDouyu;
      final huyaType =
          isHuya ? controller.huyaRankType.value : HuyaRankType.interaction;
      final isVipList = isHuya && huyaType == HuyaRankType.vip;
      final huyaTypes = huyaRankTabs.keys.toList();
      final loading = controller.contributionRankLoading.value;
      final error = controller.contributionRankError.value;
      final updatedAt = controller.contributionRankUpdatedAt.value;
      final items = controller.contributionRanks.toList();
      final fans = isHuya
          ? const <LiveContributionRankItem>[]
          : items.where(_hasRankFanBadge).toList();
      final showFanFilter = fans.isNotEmpty && fans.length < items.length;
      final visibleItems = showFanFilter && _fansOnly ? fans : items;
      final visible = {
        for (final (index, item) in visibleItems.indexed)
          'rank:${item.rank}:${item.userName}:$index': item,
      };
      final scoreLabel = _rankScoreLabel(
        isHuya: isHuya,
        isDouyu: isDouyu,
        huyaType: huyaType,
        scoresUnavailable:
            items.isNotEmpty && items.every((item) => item.scoreText.isEmpty),
      );
      return NativeRoomList(
        title: controller.contributionRankTitle,
        onClose: widget.onClose,
        onBack: widget.onBack,
        fallback: LiveContributionRankPanel(controller: controller),
        refreshable: true,
        refreshing: loading,
        actions: [
          roomListRow('refresh', '刷新榜单',
              symbol: 'arrow.clockwise', enabled: !loading),
        ],
        items: [
          if (isHuya)
            roomListRow(
              'huya-rank',
              '虎牙榜单',
              kind: 'segments',
              labels: [for (final type in huyaTypes) huyaRankTabs[type]!.label],
              value: huyaTypes.indexOf(huyaType),
            )
          else if (showFanFilter)
            roomListRow(
              'rank-view',
              '榜单筛选',
              kind: 'segments',
              labels: [isDouyu ? '亲密' : '贡献', '粉丝牌'],
              value: _fansOnly ? 1 : 0,
            ),
          roomListRow(
            'summary',
            visible.isEmpty ? scoreLabel : '$scoreLabel · ${visible.length} 人',
            subtitle: updatedAt == null || isHuya
                ? null
                : '${Utils.parseTime(updatedAt)} 更新',
            kind: 'info',
          ),
          if (loading && visible.isEmpty)
            roomListRow('loading', '正在读取排行榜', kind: 'progress')
          else if (error != null)
            roomListRow(
              'retry',
              '榜单加载失败，点击重试',
              subtitle: error,
              symbol: 'arrow.clockwise',
              kind: 'button',
            )
          else if (visible.isEmpty)
            roomListRow('empty', '当前没有可显示的排行榜', kind: 'info'),
          for (final entry in visible.entries)
            _nativeRankRow(entry.key, entry.value, isVipList: isVipList),
        ],
        onEvent: (id, event, value) {
          if (event == 'refresh' ||
              (event == 'tap' && (id == 'refresh' || id == 'retry'))) {
            controller.fetchContributionRank(forceRefresh: true);
          } else if (event == 'change' && value is int) {
            if (id == 'huya-rank' && value >= 0 && value < huyaTypes.length) {
              controller.selectHuyaRank(huyaTypes[value]);
            } else if (id == 'rank-view') {
              setState(() => _fansOnly = value == 1);
            }
          } else if (visible[id] case final item?) {
            if (event == 'tap') controller.showUserActions(item.userName);
            if (event == 'holdStart') controller.copyUserName(item.userName);
          }
        },
      );
    });
  }
}

Map<String, Object> _nativeRankRow(
  String id,
  LiveContributionRankItem item, {
  required bool isVipList,
}) {
  final subtitle = [
    if (!isVipList) _formatRankMetric(item.scoreText),
    if ((item.userLevelText ?? '').isNotEmpty)
      item.userLevelText!
    else if ((item.userLevel ?? 0) > 0)
      'Lv.${item.userLevel}',
    if (_hasRankFanBadge(item))
      [
        if ((item.fansName ?? '').isNotEmpty) item.fansName! else '粉丝牌',
        if ((item.fansLevel ?? 0) > 0) 'Lv.${item.fansLevel}',
      ].join(' '),
    if (!isVipList && (item.scoreDetail ?? '').isNotEmpty) item.scoreDetail!,
  ].join(' · ');
  return roomListRow(
    id,
    '${item.rank}. ${item.userName}',
    subtitle: subtitle,
    image: item.avatar,
    symbol: !isVipList && item.rank >= 1 && item.rank <= 3
        ? 'medal'
        : 'person.crop.circle',
    holdLabel: '复制用户名',
  );
}

bool _hasRankFanBadge(LiveContributionRankItem item) =>
    (item.fansName ?? '').trim().isNotEmpty ||
    (item.fansIcon ?? '').trim().isNotEmpty ||
    (item.fansLevel ?? 0) > 0;

String _rankScoreLabel({
  required bool isHuya,
  required bool isDouyu,
  required HuyaRankType huyaType,
  required bool scoresUnavailable,
}) {
  if (isHuya) {
    return switch (huyaType) {
      HuyaRankType.interaction => scoresUnavailable ? '虎牙暂未提供互动值' : '近 7 天互动值',
      HuyaRankType.fans => '近 7 天亲密度增长',
      HuyaRankType.superFans => '超粉亲密度',
      HuyaRankType.guardian => '陪伴天数',
      HuyaRankType.vip => '贵宾名单',
    };
  }
  if (scoresUnavailable) {
    return isDouyu ? '暂未提供亲密度' : '暂未提供贡献值';
  }
  return isDouyu ? '亲密度' : '贡献值';
}

String _formatRankMetric(String value) {
  if (value.isEmpty) return '—';
  final numeric = int.tryParse(value);
  return numeric == null
      ? value
      : NumberFormat.decimalPattern().format(numeric);
}

class LiveContributionRankPanel extends StatelessWidget {
  final LiveRoomController controller;

  const LiveContributionRankPanel({
    super.key,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) => Obx(() => _RankPanel(
        key: ValueKey((controller.site.id, controller.roomId)),
        controller: controller,
      ));
}

enum _RankView { main, fans }

class _RankPanel extends StatefulWidget {
  const _RankPanel({super.key, required this.controller});

  final LiveRoomController controller;

  @override
  State<_RankPanel> createState() => _RankPanelState();
}

class _RankPanelState extends State<_RankPanel> {
  _RankView _selectedView = _RankView.main;

  LiveRoomController get controller => widget.controller;
  bool get _isHuya => controller.site.id == Constant.kHuya;
  bool get _isDouyu => controller.site.id == Constant.kDouyu;
  HuyaRankType get _huyaType => controller.huyaRankType.value;
  bool get _isVipList => _isHuya && _huyaType == HuyaRankType.vip;

  bool get _scoresUnavailable =>
      controller.contributionRanks.isNotEmpty &&
      controller.contributionRanks.every((item) => item.scoreText.isEmpty);

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final items = controller.contributionRanks.toList();
      final fans = _isHuya
          ? const <LiveContributionRankItem>[]
          : items.where(_hasRankFanBadge).toList();
      final showFans = fans.isNotEmpty && fans.length < items.length;
      final filteredItems =
          showFans && _selectedView == _RankView.fans ? fans : items;
      // 粉丝牌筛选可能跳过前几名，保留实际名次和对应的奖牌。
      final podium = _isVipList
          ? <LiveContributionRankItem>[]
          : filteredItems.take(3).takeWhile((item) => item.rank <= 3).toList();
      final loading = controller.contributionRankLoading.value;
      final error = controller.contributionRankError.value;

      final refreshable = RefreshIndicator(
        onRefresh: () => controller.fetchContributionRank(forceRefresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppStyle.edgeInsetsA12,
          children: [
            _buildSummary(context, filteredItems.length, loading),
            if (error != null && items.isNotEmpty) ...[
              _buildInlineError(context, error),
              AppStyle.vGap12,
            ],
            if (loading && items.isEmpty) _buildLoading(context),
            if (!loading && error != null && items.isEmpty)
              _buildError(context, error),
            if (!loading && error == null && items.isEmpty)
              _buildEmpty(
                context,
                controller.site.id == Constant.kXiaohongshu
                    ? "小红书贡献榜暂不可用"
                    : "当前没有可显示的$_panelTitle",
              ),
            if (podium.isNotEmpty) ...[
              _buildTopThree(context, podium),
              if (filteredItems.length > podium.length) AppStyle.vGap12,
            ],
            for (final item in filteredItems.skip(podium.length))
              Padding(
                padding: AppStyle.edgeInsetsB8,
                child: _buildRankTile(context, item),
              ),
          ],
        ),
      );
      final list = LiveRoomScrollFade(child: refreshable);
      if (_isHuya) {
        return LiveRankSwitcher(
          tabs: huyaRankTabs,
          selected: _huyaType,
          onSelected: controller.selectHuyaRank,
          child: list,
        );
      }
      if (!showFans) return list;
      return LiveRankSwitcher(
        tabs: {
          _RankView.main: (
            label: _isDouyu ? "亲密" : "贡献",
            icon: Icons.emoji_events_outlined,
            activeIcon: Icons.emoji_events,
          ),
          _RankView.fans: (
            label: "粉丝牌",
            icon: Icons.people_outline,
            activeIcon: Icons.people,
          ),
        },
        selected: _selectedView,
        onSelected: (value) => setState(() => _selectedView = value),
        child: list,
      );
    });
  }

  Widget _buildSummary(BuildContext context, int total, bool loading) {
    final updatedAt = controller.contributionRankUpdatedAt.value;
    final label = updatedAt == null || _isHuya
        ? '刷新榜单'
        : '刷新榜单（${Utils.parseTime(updatedAt)} 更新）';
    final VoidCallback? refresh = loading
        ? null
        : () => controller.fetchContributionRank(forceRefresh: true);
    return Row(
      spacing: 4,
      children: [
        Expanded(
          child: Text(
            total > 0 ? "$_scoreLabel · $total 人" : _scoreLabel,
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IosGlassButton(
          action: IosAction(label, 'arrow.clockwise', refresh),
          fallback: IconButton(
            tooltip: label,
            onPressed: refresh,
            icon: const Icon(Remix.refresh_line, size: 18),
          ),
        ),
      ],
    );
  }

  Widget _buildLoading(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56),
      child: Column(
        children: [
          const CircularProgressIndicator(),
          AppStyle.vGap12,
          Text(
            "正在读取$_panelTitle",
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context, String error) {
    final colorScheme = Theme.of(context).colorScheme;
    void retry() => controller.fetchContributionRank(forceRefresh: true);
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: AppStyle.radius12,
      ),
      padding: AppStyle.edgeInsetsA16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "榜单加载失败",
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
          ),
          AppStyle.vGap8,
          Text(
            error,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
          ),
          AppStyle.vGap12,
          IosGlassButton(
            width: 96,
            action: IosAction('重试', 'arrow.clockwise', retry, showLabel: true),
            fallback: FilledButton.tonalIcon(
              onPressed: retry,
              icon: const Icon(Remix.refresh_line),
              label: const Text('重试'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context, String text) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: AppStyle.radius12,
      ),
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
      child: Column(
        children: [
          Icon(
            Remix.inbox_archive_line,
            size: 32,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          AppStyle.vGap12,
          Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildInlineError(BuildContext context, String error) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer.withAlpha(180),
        borderRadius: AppStyle.radius12,
      ),
      padding: AppStyle.edgeInsetsA12,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Remix.error_warning_line),
          AppStyle.hGap8,
          Expanded(
            child: Text(
              "刷新失败，当前显示的是上一次成功获取的榜单。\n$error",
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopThree(
    BuildContext context,
    List<LiveContributionRankItem> items,
  ) {
    final displayOrder = <LiveContributionRankItem>[
      if (items.length > 1) items[1],
      items.first,
      if (items.length > 2) items[2],
    ];
    final heights = <int, double>{1: 176, 2: 152, 3: 140};

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: displayOrder
          .map(
            (item) => Expanded(
              child: Padding(
                padding: AppStyle.edgeInsetsH4,
                child: _buildTopCard(
                  context,
                  item,
                  height: heights[item.rank] ?? 136,
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildTopCard(
    BuildContext context,
    LiveContributionRankItem item, {
    required double height,
  }) {
    final colors = _rankColors(item.rank, context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: AppStyle.radius24,
        onTap: () => controller.showUserActions(item.userName),
        onLongPress: () => controller.copyUserName(item.userName),
        child: Container(
          constraints: BoxConstraints(minHeight: height),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: AppStyle.radius24,
            boxShadow: [
              BoxShadow(
                color: colors.last.withAlpha(60),
                blurRadius: 20,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              CircleAvatar(
                radius: item.rank == 1 ? 30 : 24,
                backgroundColor: Colors.white,
                child: ClipOval(
                  child: NetImage(
                    item.avatar,
                    width: item.rank == 1 ? 56 : 44,
                    height: item.rank == 1 ? 56 : 44,
                  ),
                ),
              ),
              AppStyle.vGap8,
              Text(
                "#${item.rank}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              AppStyle.vGap4,
              Text(
                item.userName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              AppStyle.vGap4,
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _formatRankMetric(item.scoreText),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white.withAlpha(220),
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRankTile(BuildContext context, LiveContributionRankItem item) {
    final colorScheme = Theme.of(context).colorScheme;

    return GlassSurface(
      role: GlassSurfaceRole.content,
      radius: 12,
      onTap: () => controller.showUserActions(item.userName),
      onLongPress: () => controller.copyUserName(item.userName),
      fallbackColor: Theme.of(context).cardColor,
      fallbackBorder: true,
      child: Container(
        padding: AppStyle.edgeInsetsA12,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: AppStyle.radius12,
              ),
              child: Text(
                item.rank.toString(),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            AppStyle.hGap12,
            NetImage(
              item.avatar,
              width: 44,
              height: 44,
              borderRadius: 22,
            ),
            AppStyle.hGap12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item.userName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      if (!_isVipList) ...[
                        AppStyle.hGap8,
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _formatRankMetric(item.scoreText),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  AppStyle.vGap8,
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if ((item.userLevelIcon ?? "").isNotEmpty)
                        ClipRRect(
                          borderRadius: AppStyle.radius8,
                          child: NetImage(
                            item.userLevelIcon!,
                            width: 32,
                            height: 16,
                            fit: BoxFit.contain,
                          ),
                        )
                      else if ((item.userLevelText ?? "").isNotEmpty)
                        _buildTag(
                          context,
                          label: item.userLevelText!,
                          icon: Remix.vip_crown_2_line,
                        ),
                      if ((item.fansIcon ?? "").isNotEmpty)
                        ClipRRect(
                          borderRadius: AppStyle.radius8,
                          child: NetImage(
                            item.fansIcon!,
                            width: 32,
                            height: 16,
                            fit: BoxFit.contain,
                          ),
                        ),
                      if ((item.fansName ?? "").isNotEmpty ||
                          (item.fansLevel ?? 0) > 0)
                        _buildTag(
                          context,
                          label: [
                            if ((item.fansName ?? "").isNotEmpty)
                              item.fansName!,
                            if ((item.fansLevel ?? 0) > 0)
                              "Lv.${item.fansLevel}",
                          ].join(" "),
                          icon: Remix.heart_3_line,
                        ),
                      if (!_isVipList && (item.scoreDetail ?? "").isNotEmpty)
                        Text(
                          item.scoreDetail!,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTag(
    BuildContext context, {
    required String label,
    required IconData icon,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: AppStyle.radius12,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12),
          AppStyle.hGap4,
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  List<Color> _rankColors(int rank, BuildContext context) {
    switch (rank) {
      case 1:
        return const [Color(0xFFFFD86F), Color(0xFFFFA53A)];
      case 2:
        return const [Color(0xFFDCE8F7), Color(0xFF89A2C3)];
      case 3:
        return const [Color(0xFFF4C8A1), Color(0xFFD7844B)];
      default:
        final color = Theme.of(context).colorScheme.primaryContainer;
        return [color, color.withAlpha(200)];
    }
  }

  String get _panelTitle => _isHuya
      ? "直播间${huyaRankTabs[_huyaType]!.label}榜"
      : _isDouyu
          ? "直播间亲密榜"
          : "直播间贡献榜";

  String get _scoreLabel => _rankScoreLabel(
        isHuya: _isHuya,
        isDouyu: _isDouyu,
        huyaType: _isHuya ? _huyaType : HuyaRankType.interaction,
        scoresUnavailable: _scoresUnavailable,
      );
}
