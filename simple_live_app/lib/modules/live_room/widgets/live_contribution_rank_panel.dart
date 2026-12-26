import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_rank_switcher.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_scroll_fade.dart';
import 'package:simple_live_app/widgets/glass/glass_popup_menu.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_core/simple_live_core.dart';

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

enum _RankView { main, fans, high }

enum _RankFilter {
  all("全部"),
  top10("前十"),
  high("高互动");

  const _RankFilter(this.label);
  final String label;
}

class _RankPanel extends StatefulWidget {
  const _RankPanel({super.key, required this.controller});

  final LiveRoomController controller;

  @override
  State<_RankPanel> createState() => _RankPanelState();
}

class _RankPanelState extends State<_RankPanel> {
  _RankView _selectedView = _RankView.main;
  _RankFilter _selectedFilter = _RankFilter.all;

  LiveRoomController get controller => widget.controller;
  bool get _isHuya => controller.site.id == Constant.kHuya;
  bool get _isDouyu => controller.site.id == Constant.kDouyu;
  HuyaRankType get _huyaType => controller.huyaRankType.value;
  bool get _isVipList => _isHuya && _huyaType == HuyaRankType.vip;

  bool get _scoresUnavailable =>
      controller.contributionRanks.isNotEmpty &&
      controller.contributionRanks.every((item) => item.scoreText.isEmpty);

  bool get _showHighFilter =>
      _isHuya && _huyaType == HuyaRankType.interaction && !_scoresUnavailable;

  _RankFilter get _filter =>
      _selectedFilter == _RankFilter.high && !_showHighFilter
          ? _RankFilter.all
          : _selectedFilter;

  bool _hasBadge(LiveContributionRankItem item) =>
      (item.fansName ?? "").trim().isNotEmpty ||
      (item.fansIcon ?? "").trim().isNotEmpty ||
      (item.fansLevel ?? 0) > 0;

  // 其他平台只提供一份榜单，分页沿用原有筛选，不改变平台名次。
  Map<_RankView, RankTab> _rankTabs(List<LiveContributionRankItem> items) => {
        _RankView.main: (
          label: _isDouyu ? "亲密" : "贡献",
          icon: Icons.emoji_events_outlined,
          activeIcon: Icons.emoji_events,
        ),
        if (items.any(_hasBadge))
          _RankView.fans: (
            label: "粉丝牌",
            icon: Icons.people_outline,
            activeIcon: Icons.people
          ),
        if (items.isNotEmpty && !_scoresUnavailable)
          _RankView.high: (
            label: _isDouyu ? "高亲密" : "高贡献",
            icon: Icons.star_border,
            activeIcon: Icons.star
          ),
      };

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final items = controller.contributionRanks.toList();
      final tabs = _isHuya ? null : _rankTabs(items);
      // Drop invalid selections permanently, even if later refreshes restore
      // the missing scores or badges.
      if (tabs != null && !tabs.containsKey(_selectedView)) {
        _selectedView = _RankView.main;
        _selectedFilter = _RankFilter.all;
      }
      if (!_showHighFilter && _selectedFilter == _RankFilter.high) {
        _selectedFilter = _RankFilter.all;
      }
      final view = _selectedView;
      final ranked = switch (view) {
        _RankView.main => items,
        _RankView.fans => items.where(_hasBadge).toList(),
        _RankView.high => _highScores(items),
      };
      final filteredItems = switch (_filter) {
        _RankFilter.top10 => ranked.take(10).toList(),
        _RankFilter.high => _highScores(ranked),
        _RankFilter.all => ranked,
      };
      // 粉丝牌等筛选可能跳过前几名，保留实际名次和对应的奖牌。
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
            _buildSummary(context, ranked.length, loading),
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
      if (tabs != null) {
        if (tabs.length == 1) return list;
        return LiveRankSwitcher(
          tabs: tabs,
          selected: view,
          onSelected: (value) => setState(() {
            _selectedView = value;
            _selectedFilter = _RankFilter.all;
          }),
          child: list,
        );
      }
      return LiveRankSwitcher(
        tabs: huyaRankTabs,
        selected: _huyaType,
        onSelected: (type) {
          setState(() => _selectedFilter = _RankFilter.all);
          controller.selectHuyaRank(type);
        },
        child: list,
      );
    });
  }

  Widget _buildSummary(BuildContext context, int total, bool loading) {
    final updatedAt = controller.contributionRankUpdatedAt.value;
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
        if (total > 0)
          GlassPopupMenu<_RankFilter>(
            tooltip: "筛选榜单",
            selectedValue: _filter,
            onSelected: (value) => setState(() => _selectedFilter = value),
            items: [
              for (final option in _RankFilter.values)
                if (option != _RankFilter.high || _showHighFilter)
                  GlassPopupMenuItem(option, option.label),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Text(_filter.label,
                      style: Theme.of(context).textTheme.labelMedium),
                  const Icon(Remix.arrow_down_s_line, size: 16),
                ],
              ),
            ),
          ),
        IconButton(
          tooltip: updatedAt == null || _isHuya
              ? "刷新榜单"
              : "刷新榜单（${Utils.parseTime(updatedAt)} 更新）",
          onPressed: loading
              ? null
              : () => controller.fetchContributionRank(forceRefresh: true),
          icon: const Icon(Remix.refresh_line, size: 18),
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
          FilledButton.tonalIcon(
            onPressed: () =>
                controller.fetchContributionRank(forceRefresh: true),
            icon: const Icon(Remix.refresh_line),
            label: const Text("重试"),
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
                  _formatMetric(item.scoreText),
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

    return Material(
        color: Theme.of(context).cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: AppStyle.radius12,
          side: BorderSide(color: Colors.grey.withAlpha(24)),
        ),
        child: InkWell(
          borderRadius: AppStyle.radius12,
          onTap: () => controller.showUserActions(item.userName),
          onLongPress: () => controller.copyUserName(item.userName),
          child: Padding(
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
                                  _formatMetric(item.scoreText),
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
                          if (!_isVipList &&
                              (item.scoreDetail ?? "").isNotEmpty)
                            Text(
                              item.scoreDetail!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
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
        ));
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

  List<LiveContributionRankItem> _highScores(
    List<LiveContributionRankItem> items,
  ) {
    final parsedScores = items
        .map((item) => _parseScoreValue(item.scoreText))
        .whereType<double>()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    if (parsedScores.isEmpty) {
      return items.take(10).toList();
    }
    final index = ((parsedScores.length * 0.3).ceil() - 1)
        .clamp(0, parsedScores.length - 1);
    final threshold = parsedScores[index];
    return items.where((item) {
      final score = _parseScoreValue(item.scoreText);
      return score != null && score >= threshold;
    }).toList();
  }

  double? _parseScoreValue(String text) {
    final raw = text.trim().toLowerCase().replaceAll(",", "");
    if (raw.isEmpty) {
      return null;
    }
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(raw);
    if (match == null) {
      return null;
    }
    final value = double.tryParse(match.group(1) ?? "");
    if (value == null) {
      return null;
    }
    if (raw.contains("亿")) {
      return value * 100000000;
    }
    if (raw.contains("万") || raw.contains("w")) {
      return value * 10000;
    }
    if (raw.contains("k")) {
      return value * 1000;
    }
    return value;
  }

  String get _panelTitle => _isHuya
      ? "直播间${huyaRankTabs[_huyaType]!.label}榜"
      : _isDouyu
          ? "直播间亲密榜"
          : "直播间贡献榜";

  String get _scoreLabel {
    if (_isHuya) {
      return switch (_huyaType) {
        HuyaRankType.interaction =>
          _scoresUnavailable ? "虎牙暂未提供互动值" : "近 7 天互动值",
        HuyaRankType.fans => "近 7 天亲密度增长",
        HuyaRankType.superFans => "超粉亲密度",
        HuyaRankType.guardian => "陪伴天数",
        HuyaRankType.vip => "贵宾名单",
      };
    }
    if (_scoresUnavailable) {
      return _isDouyu ? "暂未提供亲密度" : "暂未提供贡献值";
    }
    if (_isDouyu) {
      return "亲密度";
    }
    return "贡献值";
  }

  String _formatMetric(String value) {
    if (value.isEmpty) return "—";
    final numeric = int.tryParse(value);
    if (numeric != null) {
      return NumberFormat.decimalPattern().format(numeric);
    }
    return value;
  }
}
