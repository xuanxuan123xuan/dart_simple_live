import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_contribution_rank_panel.dart';
import 'package:simple_live_app/services/live_link_health_presentation.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_core/simple_live_core.dart';

typedef QuickAccessItemCallback = FutureOr<void> Function(String key);

class LiveRoomQuickAccessPanel extends StatefulWidget {
  const LiveRoomQuickAccessPanel({
    super.key,
    required this.controller,
    required this.onOpenItem,
    required this.onClose,
    this.initialDiagnostics = false,
    this.initialItem,
    this.isBottomSheet = false,
  });

  final LiveRoomController controller;

  /// 全屏时传 null，各项直接在当前面板内展示。
  final QuickAccessItemCallback? onOpenItem;
  final VoidCallback onClose;
  final bool initialDiagnostics;
  final String? initialItem;
  final bool isBottomSheet;

  @override
  State<LiveRoomQuickAccessPanel> createState() =>
      _LiveRoomQuickAccessPanelState();
}

class _LiveRoomQuickAccessPanelState extends State<LiveRoomQuickAccessPanel> {
  String? _activeItem;
  bool get _showDiagnostics => _activeItem == "network_diagnostics";
  Widget? _selectionBody;
  bool _diagnosticsRunning = false;
  NetworkDiagnosisResult? _endpointResult;
  LiveLinkHealthPresentation? _healthPresentation;
  List<MapEntry<String, String>> _playbackRows = const [];
  String _summary = "";
  final List<StreamSubscription<dynamic>> _recommendationSubscriptions = [];
  bool _recommendationPreparationScheduled = false;

  @override
  void initState() {
    super.initState();
    _watchRecommendationDetail();
    if (_shouldPrepareRecommendation) {
      unawaited(widget.controller.prepareCategoryRecommendation());
    }
    if (widget.initialDiagnostics) {
      _enterItem("network_diagnostics");
    } else if (widget.initialItem != null) {
      _enterItem(widget.initialItem!);
    } else if (widget.onOpenItem == null) {
      final keys = widget.controller.enabledQuickAccessKeys;
      if (keys.length == 1) _enterItem(keys.single);
    }
  }

  @override
  void didUpdateWidget(covariant LiveRoomQuickAccessPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (_showDiagnostics) {
        oldWidget.controller.setPlaybackDiagnosticsActive(false);
      }
      _cancelRecommendationSubscriptions();
      _watchRecommendationDetail();
      if (_shouldPrepareRecommendation) {
        unawaited(widget.controller.prepareCategoryRecommendation());
      }
      if (_activeItem case final key?) _enterItem(key);
    }
  }

  bool get _shouldPrepareRecommendation =>
      !widget.initialDiagnostics &&
      widget.controller.enabledQuickAccessKeys.contains("recommendation");

  void _watchRecommendationDetail() {
    final controller = widget.controller;
    _recommendationSubscriptions.addAll([
      controller.detail.listen((_) => _scheduleRecommendationPreparation()),
      controller.rxSite.listen((_) => _scheduleRecommendationPreparation()),
      controller.rxRoomId.listen((_) => _scheduleRecommendationPreparation()),
    ]);
  }

  void _scheduleRecommendationPreparation() {
    if (_recommendationPreparationScheduled) return;
    _recommendationPreparationScheduled = true;
    // Detail and canonical room identity are committed in the same synchronous
    // turn. Let that commit finish before selecting a resolution request key.
    scheduleMicrotask(() {
      _recommendationPreparationScheduled = false;
      if (mounted &&
          _shouldPrepareRecommendation &&
          widget.controller.shouldPrepareCategoryRecommendation()) {
        unawaited(widget.controller.prepareCategoryRecommendation());
      }
    });
  }

  void _cancelRecommendationSubscriptions() {
    for (final subscription in _recommendationSubscriptions) {
      unawaited(subscription.cancel());
    }
    _recommendationSubscriptions.clear();
  }

  @override
  void dispose() {
    if (_showDiagnostics) {
      widget.controller.setPlaybackDiagnosticsActive(false);
    }
    _cancelRecommendationSubscriptions();
    super.dispose();
  }

  /// 设置中直接打开的诊断页没有快捷入口上级。
  bool get _canReturnToQuickAccess =>
      _activeItem != null && !widget.initialDiagnostics;

  void _openItem(String key) {
    if (_activeItem != null) return;
    final openExternally = widget.onOpenItem;
    if (openExternally != null && key != "network_diagnostics") {
      openExternally(key);
      return;
    }
    setState(() => _enterItem(key));
  }

  void _enterItem(String key) {
    _activeItem = key;
    final controller = widget.controller;
    // 这些构造方法持有筛选状态或发起首屏请求，每次进入只调用一次。
    switch (key) {
      case "follow":
        _selectionBody = controller.buildFollowUserSelection(
          onClose: widget.onClose,
          enableHoldPreview: true,
        );
      case "history":
        _selectionBody =
            controller.buildHistorySelection(onClose: widget.onClose);
      case "recommendation":
        _selectionBody = _buildRecommendationBody();
      case "contribution_rank":
        unawaited(controller.fetchContributionRank(forceRefresh: true));
        _selectionBody = LiveContributionRankPanel(controller: controller);
      case "network_diagnostics":
        controller.setPlaybackDiagnosticsActive(true);
        unawaited(_runDiagnostics());
    }
  }

  Widget _buildRecommendationBody() {
    final controller = widget.controller;
    // 仅启用同类推荐时，面板可能先于分区识别完成打开。
    Widget? list;
    return Obx(() {
      if (!controller.hasCategoryRecommendation) {
        list = null;
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(controller.quickAccessSubtitle("recommendation")),
          ),
        );
      }
      // 直播详情轮询不应重置分页，切换房间或分区后才重新加载。
      final key = ValueKey(controller.currentRecommendationKey);
      if (list?.key != key) {
        list = Builder(
          key: key,
          builder: (_) => controller.buildCategoryRecommendationSelection(
            onClose: widget.onClose,
          ),
        );
      }
      return list!;
    });
  }

  void _returnToQuickAccess() {
    if (_showDiagnostics) widget.controller.setPlaybackDiagnosticsActive(false);
    setState(() {
      _activeItem = null;
      _selectionBody = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 这里不拦截 pop：点击遮罩走的是 Navigator.maybePop，与系统返回同一条路径，
    // 一旦拦截就会被吞成“退回快捷入口”而关不掉容器。返回快捷入口只保留头部箭头
    // 这一个显式入口，pop 一律直接关闭整个面板。
    return Column(
      children: [
        const SizedBox(height: 12),
        _buildPanelHeader(),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: switch (_activeItem) {
              null => _buildQuickAccessPage(),
              "network_diagnostics" => _buildDiagnosticsPage(),
              final key => PrimaryScrollController.none(
                  key: ValueKey(key),
                  child: _selectionBody!,
                ),
            },
          ),
        ),
      ],
    );
  }

  Widget _buildQuickAccessPage() {
    final keys = widget.controller.enabledQuickAccessKeys;
    if (keys.isEmpty) {
      return ListView(
        key: const ValueKey("quick_access_empty"),
        padding: EdgeInsets.zero,
        children: const [
          Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text("没有已启用的快捷入口")),
          ),
        ],
      );
    }
    return ListView(
      key: const ValueKey("quick_access_list"),
      padding: const EdgeInsets.only(bottom: 12),
      children: keys.map(_buildQuickAccessTile).toList(),
    );
  }

  Widget _buildQuickAccessTile(String key) {
    if (key == "recommendation") {
      return Obx(() => _buildQuickAccessTileContent(key));
    }
    return _buildQuickAccessTileContent(key);
  }

  Widget _buildQuickAccessTileContent(String key) {
    final item = Constant.allLiveRoomQuickAccess[key]!;
    final enabled =
        key != "recommendation" || widget.controller.hasCategoryRecommendation;
    return ListTile(
      leading: Icon(item.iconData),
      title: Text(widget.controller.quickAccessTitle(key)),
      subtitle: Text(widget.controller.quickAccessSubtitle(key)),
      trailing: const Icon(Icons.chevron_right),
      enabled: enabled,
      onTap: enabled ? () => _openItem(key) : null,
    );
  }

  Widget _buildDiagnosticsPage() {
    return ListView(
      key: const ValueKey("quick_access_diagnostics"),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        if (_diagnosticsRunning)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else ...[
          _buildHealthSection(),
          const SizedBox(height: 12),
          _buildSectionTitle("网络诊断"),
          _buildEndpointSection(),
          const SizedBox(height: 12),
          _buildSectionTitle("播放信息"),
          _buildPlaybackSection(),
        ],
      ],
    );
  }

  Widget _buildPanelHeader() {
    final diagnostics = _showDiagnostics;
    final canReturn = _canReturnToQuickAccess;
    final close = !canReturn && (diagnostics || widget.isBottomSheet);
    final title = _activeItem == null
        ? '快捷入口'
        : widget.controller.quickAccessTitle(_activeItem!);
    final backLabel = canReturn ? '返回快捷入口' : '关闭';
    final goBack = canReturn ? _returnToQuickAccess : widget.onClose;
    final VoidCallback? retest = _diagnosticsRunning ? null : _runDiagnostics;
    final showClose = canReturn && widget.isBottomSheet;
    return IosActionBar(
      status: title,
      splitAt: 1,
      actions: [
        IosAction(backLabel, close ? 'xmark' : 'chevron.backward', goBack),
        if (diagnostics) IosAction('重新测试', 'arrow.clockwise', retest),
        if (showClose) IosAction('关闭', 'xmark', widget.onClose),
      ],
      fallback: Row(
        spacing: 4,
        children: [
          IconButton(
            tooltip: backLabel,
            onPressed: goBack,
            icon: Icon(close ? Icons.close : Icons.arrow_back),
          ),
          Expanded(
            child: Text(
              title,
              key: const ValueKey('quick_access_title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          if (diagnostics)
            IconButton(
              tooltip: '重新测试',
              onPressed: retest,
              icon: const Icon(Icons.refresh),
            ),
          if (showClose)
            IconButton(
              tooltip: '关闭',
              onPressed: widget.onClose,
              icon: const Icon(Icons.close),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildHealthSection() {
    final presentation = _healthPresentation;
    return GlassSurface(
      role: GlassSurfaceRole.content,
      radius: 12,
      liveBackdrop: false,
      padding: const EdgeInsets.all(12),
      fallbackColor: Colors.black.withAlpha(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  "直播链路健康度",
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                presentation?.levelLabel ?? liveLinkHealthDataUnavailableLabel,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 6),
              Text(
                presentation?.scoreLabel ?? liveLinkHealthDataUnavailableLabel,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            "主要原因：${presentation?.primaryCauseLabel ?? liveLinkHealthDataUnavailableLabel}",
            style: const TextStyle(fontSize: 12),
          ),
          if (presentation != null) ...[
            const SizedBox(height: 8),
            for (final row in presentation.rows)
              _buildValueRow(row.label, row.value),
          ],
        ],
      ),
    );
  }

  Widget _buildEndpointSection() {
    final result = _endpointResult;
    return GlassSurface(
      role: GlassSurfaceRole.content,
      radius: 12,
      liveBackdrop: false,
      padding: const EdgeInsets.all(12),
      fallbackColor: Colors.black.withAlpha(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (result != null) ...[
            _buildValueRow("当前播放端点", result.host),
            _buildValueRow(
              "连接状态",
              result.lost == result.samples
                  ? "不可达"
                  : result.lost > 0
                      ? "${result.samples} 次中 ${result.lost} 次连接失败"
                      : "连接正常",
            ),
            _buildValueRow(
              "连接耗时",
              result.lost == result.samples
                  ? "不可达"
                  : "${result.avgMs.toStringAsFixed(0)}ms（${result.latencyLabel}）",
            ),
          ],
          Text(
            _summary.isEmpty ? "当前没有可检测的直播线路。" : _summary,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaybackSection() {
    if (_playbackRows.isEmpty) {
      return GlassSurface(
        role: GlassSurfaceRole.content,
        radius: 12,
        liveBackdrop: false,
        padding: const EdgeInsets.all(12),
        fallbackColor: Colors.black.withAlpha(10),
        child: const Text("当前没有可显示的播放信息"),
      );
    }
    final primaryRows = _playbackRows.take(6).toList();
    final detailRows = _playbackRows.skip(6).toList();
    return GlassSurface(
      role: GlassSurfaceRole.content,
      radius: 12,
      liveBackdrop: false,
      fallbackColor: Colors.black.withAlpha(10),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                for (final row in primaryRows)
                  _buildCopyableValueRow(row.key, row.value),
              ],
            ),
          ),
          if (detailRows.isNotEmpty)
            ExpansionTile(
              title: const Text("详细播放信息"),
              children: [
                for (final row in detailRows)
                  ListTile(
                    dense: true,
                    title: Text(row.key),
                    subtitle: Text(row.value),
                    onTap: () => _copyValue(row.key, row.value),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildValueRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCopyableValueRow(String label, String value) {
    return InkWell(
      onTap: () => _copyValue(label, value),
      child: _buildValueRow(label, value),
    );
  }

  Future<void> _copyValue(String label, String value) {
    return Clipboard.setData(ClipboardData(text: "$label\n$value"));
  }

  Future<void> _runDiagnostics() async {
    if (_diagnosticsRunning) return;
    setState(() => _diagnosticsRunning = true);

    NetworkDiagnosisResult? endpointResult;
    List<MapEntry<String, String>> playbackRows = const [];
    String summary = "";
    final endpointFuture = NetworkDiagnoseService.diagnosePlaybackUrl(
      widget.controller.currentNetworkDiagnosePlaybackUrl,
    );
    final playbackRowsFuture = widget.controller.readPlaybackDiagnosticRows();
    try {
      endpointResult = await endpointFuture;
      summary = NetworkDiagnoseService.summarizePlaybackEndpoint(
        endpointResult,
      );
    } catch (_) {
      summary = "诊断暂时失败，请稍后重试。";
    }
    try {
      playbackRows = await playbackRowsFuture;
    } catch (_) {
      playbackRows = const [];
    }
    if (!mounted) return;

    final healthSnapshot = widget.controller.currentLiveLinkHealthSnapshot;
    setState(() {
      _endpointResult = endpointResult;
      _playbackRows = playbackRows;
      _healthPresentation = healthSnapshot == null
          ? null
          : presentLiveLinkHealthSnapshot(
              healthSnapshot,
              currentBuffering:
                  widget.controller.currentLiveLinkHealthBuffering,
            );
      _summary = summary;
      _diagnosticsRunning = false;
    });
  }
}
