import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_room_list.dart';
import 'package:simple_live_app/services/follow_service.dart';

class NativeLiveRoomFollowList extends StatefulWidget {
  const NativeLiveRoomFollowList({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onSelected,
    this.onBack,
    this.leadingItems = const [],
    this.fallbackHeader,
    this.onAction,
    this.sidePanelWidth,
    this.liveOnly = false,
  });

  final LiveRoomController controller;
  final VoidCallback onClose;
  final ValueChanged<FollowUser> onSelected;
  final VoidCallback? onBack;
  final List<Map<String, Object>> leadingItems;
  final Widget? fallbackHeader;
  final void Function(String, String, Object?)? onAction;
  final double? sidePanelWidth;
  final bool liveOnly;

  @override
  State<NativeLiveRoomFollowList> createState() =>
      _NativeLiveRoomFollowListState();
}

class _NativeLiveRoomFollowListState extends State<NativeLiveRoomFollowList>
    with WidgetsBindingObserver {
  static const _filterLabels = ['全部', '直播中', '未开播', '未知'];

  String? _tagId;
  bool _choosingTag = false;
  bool _ownsPreview = false;
  String? _holdingRow;
  late final Widget _fallbackList;

  LiveRoomController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    IosNativeTabs.blocked.addListener(_visibilityChanged);
    IosNativeTabs.session.addListener(_finishPreview);
    _fallbackList = Builder(
      builder: (_) {
        // The platform view may fail before it can report a cancelled hold.
        if (_ownsPreview) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _finishPreview();
          });
        }
        return _controller.buildFollowUserSelection(
          onClose: () {},
          onSelected: (user) => widget.onSelected(user),
          liveOnly: widget.liveOnly,
          enableHoldPreview: !widget.liveOnly,
        );
      },
    );
  }

  void _visibilityChanged() {
    if (IosNativeTabs.blocked.value) _finishPreview();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false && _ownsPreview) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _finishPreview();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    IosNativeTabs.blocked.removeListener(_visibilityChanged);
    IosNativeTabs.session.removeListener(_finishPreview);
    _finishPreview();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _finishPreview();
  }

  void _finishPreview() {
    if (!_ownsPreview) return;
    _ownsPreview = false;
    _holdingRow = null;
    _controller.finishNativeFollowPreviewPanel();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _finishPreview();
      },
      child: Obx(_buildList),
    );
  }

  Widget _buildList() {
    final service = FollowService.instance;
    final mode = widget.liveOnly
        ? 1
        : _controller.liveRoomFollowFilterMode.value.clamp(0, 3);
    final tags = widget.liveOnly
        ? const <FollowUserTag>[]
        : service.followTagList.toList();
    final tag = tags.firstWhereOrNull((item) => item.id == _tagId);
    final users = {
      for (final user in _controller.followUsersByFilterMode(mode))
        if (tag == null || user.tagNames.contains(tag.tag))
          'follow:${user.id}': user,
    };
    final refreshing = service.updating.value;
    return NativeRoomList(
      key: ValueKey(_choosingTag),
      title: _choosingTag
          ? '按标签筛选'
          : widget.liveOnly
              ? '添加直播间'
              : '关注列表',
      backLabel: _choosingTag ? '返回关注列表' : '返回快捷入口',
      onBack: _choosingTag
          ? () => setState(() => _choosingTag = false)
          : widget.onBack == null
              ? null
              : () {
                  _finishPreview();
                  widget.onBack!();
                },
      onClose: () {
        _finishPreview();
        widget.onClose();
      },
      refreshable: !_choosingTag,
      refreshing: !_choosingTag && refreshing,
      fallbackHeader: widget.fallbackHeader,
      fallback: _fallbackList,
      actions: [
        if (!_choosingTag)
          roomListRow('refresh', '刷新关注',
              symbol: 'arrow.clockwise', enabled: !refreshing),
      ],
      items: _choosingTag
          ? [
              roomListRow('tag:', '全部标签', selected: tag == null),
              for (final item in tags)
                roomListRow('tag:${item.id}', item.tag,
                    selected: tag?.id == item.id),
            ]
          : [
              ...widget.leadingItems,
              if (!widget.liveOnly)
                roomListRow(
                  'follow-mode',
                  '状态筛选',
                  kind: 'segments',
                  labels: _filterLabels,
                  value: mode,
                ),
              if (tag != null || tags.isNotEmpty)
                roomListRow('tags', '按标签筛选',
                    subtitle: tag?.tag ?? '全部标签', symbol: 'tag'),
              if (users.isEmpty)
                roomListRow(
                  'empty',
                  refreshing ? '正在刷新关注' : '当前筛选下暂无主播',
                  kind: refreshing ? 'progress' : 'info',
                ),
              for (final entry in users.entries)
                _buildFollowRow(entry.key, entry.value),
            ],
      onEvent: (id, event, value) {
        // Ending a gesture still applies when a live update has replaced its row.
        if (id == _holdingRow && event == 'holdEnd') {
          _holdingRow = null;
          _controller.endFollowHoldPreview();
          return;
        }
        if (id == _holdingRow && event == 'holdCancel') {
          _finishPreview();
          return;
        }
        if (event == 'refresh' || (id == 'refresh' && event == 'tap')) {
          if (!refreshing) unawaited(service.loadData());
        } else if (id == 'follow-mode' && event == 'change' && value is int) {
          _finishPreview();
          _controller.liveRoomFollowFilterMode.value = value.clamp(0, 3);
        } else if (id == 'tags' && event == 'tap') {
          _finishPreview();
          setState(() => _choosingTag = true);
        } else if (id.startsWith('tag:') && event == 'tap') {
          setState(() {
            _tagId = id.substring('tag:'.length);
            _choosingTag = false;
          });
        } else if (users[id] case final user?) {
          if (!widget.liveOnly && event == 'holdStart' && _canPreview(user)) {
            _ownsPreview = _controller.startFollowHoldPreview(
              user,
              nativeSidePanelWidth: widget.sidePanelWidth,
            );
            _holdingRow = _ownsPreview ? id : null;
          } else if (event == 'tap' && _canSelect(user)) {
            _finishPreview();
            widget.onSelected(user);
          }
        } else {
          widget.onAction?.call(id, event, value);
        }
      },
    );
  }

  bool _isCurrent(FollowUser user) =>
      _controller.site.id == user.siteId && _controller.roomId == user.roomId;

  bool _canSelect(FollowUser user) =>
      Sites.allSites.containsKey(user.siteId) &&
      (!widget.liveOnly || (!_isCurrent(user) && user.displayLiveStatus == 2));

  bool _canPreview(FollowUser user) =>
      PlatformUtils.supportsHoldPreview &&
      Sites.allSites.containsKey(user.siteId) &&
      !_isCurrent(user) &&
      user.displayLiveStatus == 2;

  Map<String, Object> _buildFollowRow(String id, FollowUser user) {
    final status = switch (user.displayLiveStatus) {
      2 => '直播中',
      1 => '未开播',
      _ => '状态未知',
    };
    return roomListRow(
      id,
      user.userName,
      subtitle: [
        Sites.allSites[user.siteId]?.name ?? user.siteId,
        status,
        if (user.displayLiveStatus == 2 && user.roomTitle.trim().isNotEmpty)
          user.roomTitle,
      ].join(' · '),
      image: user.face,
      symbol: user.isSpecialFollow ? 'star.fill' : 'person.crop.circle',
      selected: _isCurrent(user),
      enabled: _canSelect(user),
      holdLabel: !widget.liveOnly && _canPreview(user) ? '预览直播' : null,
    );
  }
}
