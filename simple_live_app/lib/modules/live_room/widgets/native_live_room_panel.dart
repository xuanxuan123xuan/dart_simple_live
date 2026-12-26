import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/native_follow_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_contribution_rank_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_quick_access_panel.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_live_room_history.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_live_room_recommendations.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_room_list.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';

const _panelWidth = 420.0;

bool showNativeLiveRoomPanel(
  LiveRoomController controller, {
  String? initialItem,
  bool quickAccessBack = false,
  ValueChanged<MultiRoomItem>? onAddRoom,
}) {
  if (!IosNativeList.available) return false;
  if (controller.isClosed || controller.isPlayerClosing) return true;
  final context = controller.globalPlayerKey.currentContext ?? Get.context;
  if (context == null || !context.mounted) return false;
  final fullscreen = controller.fullScreenState.value;
  final side = onAddRoom != null || !controller.useBottomSheetPlayerMenus;
  unawaited(IosListPanel.show<void>(
    context,
    side: side,
    tag: side ? 'playerSide' : 'playerSheet',
    width: _panelWidth,
    heightFactor: .85,
    child: _NativeLiveRoomPanel(
      controller: controller,
      fullscreen: fullscreen,
      side: side,
      initialItem: initialItem,
      quickAccessBack: quickAccessBack,
      onAddRoom: onAddRoom,
    ),
  ));
  return true;
}

class _NativeLiveRoomPanel extends StatefulWidget {
  const _NativeLiveRoomPanel({
    required this.controller,
    required this.fullscreen,
    required this.side,
    required this.initialItem,
    required this.quickAccessBack,
    this.onAddRoom,
  });

  final LiveRoomController controller;
  final bool fullscreen;
  final bool side;
  final String? initialItem;
  final bool quickAccessBack;
  final ValueChanged<MultiRoomItem>? onAddRoom;

  @override
  State<_NativeLiveRoomPanel> createState() => _NativeLiveRoomPanelState();
}

class _NativeLiveRoomPanelState extends State<_NativeLiveRoomPanel> {
  static const _pickerTabs = ['关注（直播中）', '历史'];
  static const _entrySymbols = {
    'follow': 'heart',
    'history': 'clock',
    'recommendation': 'rectangle.grid.2x2',
    'contribution_rank': 'trophy',
    'network_diagnostics': 'waveform.path',
  };

  final _subscriptions = <StreamSubscription<dynamic>>[];
  late final (String, String) _initialRoom;
  String? _item;
  bool _addFromHistory = false;
  bool _closed = false;

  LiveRoomController get _controller => widget.controller;
  bool get _sameRoom =>
      _initialRoom == (_controller.site.id, _controller.roomId) &&
      !_controller.isClosed &&
      !_controller.isPlayerClosing;

  @override
  void initState() {
    super.initState();
    _initialRoom = (_controller.site.id, _controller.roomId);
    _item = widget.initialItem;
    _subscriptions.addAll([
      _controller.rxSite.listen((_) => _roomChanged()),
      _controller.rxRoomId.listen((_) => _roomChanged()),
    ]);
    if (widget.onAddRoom == null && (_item == null || widget.quickAccessBack)) {
      _subscriptions.add(
        _controller.detail.listen((_) => scheduleMicrotask(() {
              if (mounted &&
                  _controller.shouldPrepareCategoryRecommendation()) {
                _prepareQuickAccess();
              }
            })),
      );
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _prepareQuickAccess());
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  void _roomChanged() {
    scheduleMicrotask(() {
      if (mounted && !_sameRoom) _close();
    });
  }

  void _prepareQuickAccess() {
    if (mounted &&
        !_closed &&
        _sameRoom &&
        _item == null &&
        _controller.enabledQuickAccessKeys.contains('recommendation')) {
      unawaited(_controller.prepareCategoryRecommendation());
    }
  }

  void _close() {
    if (!mounted || _closed) return;
    _closed = true;
    final route = ModalRoute.of(context);
    final navigator = route?.navigator;
    if (route == null || navigator == null || !route.isActive) return;
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  bool get _canAct =>
      mounted &&
      !_closed &&
      _sameRoom &&
      (ModalRoute.of(context)?.isCurrent ?? false);

  void _selectRoom(Site site, String roomId) {
    if (!_canAct) return;
    _close();
    if (_initialRoom != (site.id, roomId)) {
      unawaited(_controller.resetRoom(site, roomId));
    }
  }

  void _selectFollow(FollowUser user) {
    final site = Sites.allSites[user.siteId];
    if (site != null) _selectRoom(site, user.roomId);
  }

  void _choose(String id) {
    if (!_canAct || !_controller.enabledQuickAccessKeys.contains(id)) return;
    if (id == 'history' && !widget.fullscreen) {
      _close();
      _controller.openHistoryPage();
      return;
    }
    if (id == 'recommendation' && !_controller.hasCategoryRecommendation) {
      return;
    }
    setState(() => _item = id);
  }

  void _showMenu() {
    if (!_canAct) return;
    setState(() => _item = null);
    _prepareQuickAccess();
  }

  @override
  Widget build(BuildContext context) {
    final addRoom = widget.onAddRoom;
    if (addRoom != null) return _buildPicker(addRoom);
    final onBack = widget.quickAccessBack ? _showMenu : null;
    return switch (_item) {
      'follow' => NativeLiveRoomFollowList(
          controller: _controller,
          onClose: _close,
          onBack: onBack,
          onSelected: _selectFollow,
          sidePanelWidth: widget.side ? _panelWidth : null,
        ),
      'history' => NativeLiveRoomHistory(
          controller: _controller,
          onClose: _close,
          onBack: onBack,
          onSelected: (item, site) => _selectRoom(site, item.roomId),
        ),
      'recommendation' => NativeLiveRoomRecommendations(
          controller: _controller,
          onClose: _close,
          onBack: onBack,
          onSelected: _selectRoom,
        ),
      'contribution_rank' => NativeLiveContributionRankPanel(
          controller: _controller, onClose: _close, onBack: onBack),
      'network_diagnostics' => LiveRoomQuickAccessPanel(
          controller: _controller,
          onOpenItem: null,
          initialDiagnostics: true,
          nativeDiagnostics: true,
          onNativeBack: onBack,
          onClose: _close,
        ),
      _ => _buildQuickAccess(),
    };
  }

  Widget _buildQuickAccess() {
    return Obx(() {
      final keys = _controller.enabledQuickAccessKeys;
      return NativeRoomList(
        title: '快捷入口',
        onClose: _close,
        fallbackHasHeader: true,
        fallback: LiveRoomQuickAccessPanel(
          controller: _controller,
          onClose: _close,
          onOpenItem: _choose,
          isBottomSheet: !widget.side,
        ),
        items: [
          if (keys.isEmpty) roomListRow('empty', '没有已启用的快捷入口', kind: 'info'),
          for (final key in keys)
            roomListRow(
              key,
              _controller.quickAccessTitle(key),
              subtitle: _controller.quickAccessSubtitle(key),
              symbol: _entrySymbols[key],
              enabled: key != 'recommendation' ||
                  _controller.hasCategoryRecommendation,
            ),
        ],
        onEvent: (id, event, _) {
          if (event == 'tap') _choose(id);
        },
      );
    });
  }

  Widget _buildPicker(ValueChanged<MultiRoomItem> onAddRoom) {
    final tabs = [
      roomListRow('add-source', '选择来源',
          kind: 'segments',
          labels: _pickerTabs,
          value: _addFromHistory ? 1 : 0),
    ];
    void setSource(int index) {
      if (_canAct) setState(() => _addFromHistory = index == 1);
    }

    void onTabEvent(String id, String event, Object? value) {
      if (id == 'add-source' && event == 'change' && value is int) {
        setSource(value);
      }
    }

    void select(MultiRoomItem item) {
      if (!_canAct) return;
      _close();
      onAddRoom(item);
    }

    final fallbackTabs = SegmentedButton<int>(
      segments: [
        for (final (index, label) in _pickerTabs.indexed)
          ButtonSegment(value: index, label: Text(label)),
      ],
      selected: {_addFromHistory ? 1 : 0},
      onSelectionChanged: (value) => setSource(value.single),
    );
    if (_addFromHistory) {
      return NativeLiveRoomHistory(
        controller: _controller,
        addRoom: true,
        leadingItems: tabs,
        fallbackHeader: fallbackTabs,
        onAction: onTabEvent,
        onClose: _close,
        onSelected: (History history, Site site) => select(MultiRoomItem(
          site: site,
          roomId: history.roomId,
          userName: history.userName,
          face: history.face,
        )),
      );
    }
    return NativeLiveRoomFollowList(
      controller: _controller,
      liveOnly: true,
      onClose: _close,
      leadingItems: tabs,
      fallbackHeader: fallbackTabs,
      onAction: onTabEvent,
      onSelected: (item) => select(MultiRoomItem.fromFollow(item)),
    );
  }
}
