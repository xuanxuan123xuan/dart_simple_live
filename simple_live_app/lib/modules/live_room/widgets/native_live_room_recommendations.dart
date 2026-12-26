import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_category_recommendation.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_room_list.dart';
import 'package:simple_live_core/simple_live_core.dart';

class NativeLiveRoomRecommendations extends StatefulWidget {
  const NativeLiveRoomRecommendations({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onSelected,
    this.onBack,
  });

  final LiveRoomController controller;
  final VoidCallback onClose;
  final void Function(Site, String) onSelected;
  final VoidCallback? onBack;

  @override
  State<NativeLiveRoomRecommendations> createState() =>
      _NativeLiveRoomRecommendationsState();
}

class _NativeLiveRoomRecommendationsState
    extends State<NativeLiveRoomRecommendations> {
  late final StreamSubscription<LiveRoomDetail?> _detailSubscription;
  LiveRoomCategoryRequestKey? _requestKey;
  LiveSubCategory? _category;
  bool _resolving = false;
  bool _lastLoadWasRefresh = false;
  LiveRoomCategoryRecommendationPager<LiveRoomItem>? _pager;
  Widget? _fallbackList;

  LiveRoomController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _detailSubscription = _controller.detail.listen((_) {
      // Room detail and canonical room ID may change in the same turn.
      scheduleMicrotask(() {
        if (mounted) unawaited(_prepareCategory());
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_prepareCategory());
    });
  }

  @override
  void dispose() {
    unawaited(_detailSubscription.cancel());
    super.dispose();
  }

  Future<void> _prepareCategory({bool retry = false}) async {
    if (!mounted || _controller.isClosed || _controller.isPlayerClosing) return;
    final key = _controller.currentRecommendationKey;
    if (_requestKey == key &&
        (_resolving ||
            (!retry &&
                (_category != null ||
                    !_controller.shouldPrepareCategoryRecommendation())))) {
      return;
    }
    final detail = _controller.detail.value;
    setState(() {
      _requestKey = key;
      _category = null;
      _pager = null;
      _fallbackList = null;
      _resolving = true;
    });
    final category = await _controller.prepareCategoryRecommendation();
    if (!mounted ||
        _requestKey != key ||
        _controller.currentRecommendationKey != key) {
      return;
    }
    setState(() {
      _resolving = false;
      _category = category;
      if (category != null) {
        _pager = LiveRoomCategoryRecommendationPager(
          onChanged: () {
            if (mounted && _requestKey == key) setState(() {});
          },
        );
        _fallbackList = Builder(
          key: ValueKey(key),
          builder: (_) => _controller.buildCategoryRecommendationSelection(
            onClose: widget.onClose,
          ),
        );
      }
    });
    if (category != null) {
      await _load(refresh: true);
    } else if (_controller.detail.value != detail &&
        _controller.shouldPrepareCategoryRecommendation()) {
      await _prepareCategory();
    }
  }

  Future<void> _load({bool refresh = false}) async {
    final pager = _pager;
    final category = _category;
    final key = _requestKey;
    if (pager == null ||
        category == null ||
        key == null ||
        _controller.currentRecommendationKey != key ||
        (pager.isLoading && !refresh)) {
      return;
    }
    final site = _controller.site;
    _lastLoadWasRefresh = refresh;
    final load = refresh ? pager.refresh : pager.loadMore;
    try {
      await load(
        currentRoomId: key.roomId,
        fetchPage: (page) async {
          final result =
              await site.liveSite.getCategoryRooms(category, page: page);
          return LiveRoomCategoryRecommendationPage(
            items: result.items,
            hasMore: result.hasMore,
          );
        },
        roomIdOf: (item) => item.roomId,
      );
    } catch (_) {
      // The pager exposes the error alongside any results it already loaded.
    }
  }

  void _refresh() {
    if (_category == null) {
      unawaited(_prepareCategory(retry: true));
    } else {
      unawaited(_load(refresh: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final subtitle = _controller.currentRecommendationSubtitle;
      final pager = _pager;
      final loading = pager?.isLoading == true || _resolving;
      final error = pager?.lastError;
      final hasMore = pager?.hasMore == true;
      final rooms = <String, LiveRoomItem>{
        for (final item in pager?.items ?? const <LiveRoomItem>[])
          'recommendation:${item.roomId}': item,
      };
      return NativeRoomList(
        title: '同类推荐',
        onClose: widget.onClose,
        onBack: widget.onBack,
        refreshable: true,
        refreshing: _resolving || pager?.isRefreshing == true,
        fallback: _fallbackList ??
            Center(
              child: TextButton(onPressed: _refresh, child: Text(subtitle)),
            ),
        actions: [
          roomListRow('refresh', '刷新同类推荐',
              symbol: 'arrow.clockwise', enabled: !loading),
        ],
        items: [
          roomListRow('category', subtitle, kind: 'info'),
          for (final entry in rooms.entries)
            roomListRow(
              entry.key,
              entry.value.title,
              subtitle:
                  '${entry.value.userName} · 热度 ${Utils.onlineToString(entry.value.online)}',
              image: entry.value.cover,
              symbol: 'play.rectangle',
            ),
          if (loading)
            roomListRow('loading', '正在加载同类推荐', kind: 'progress')
          else if (error != null)
            roomListRow('retry', '加载失败，点击重试',
                subtitle: _controller.exceptionToString(error),
                symbol: 'arrow.clockwise',
                kind: 'button')
          else if (hasMore)
            roomListRow(
              'more',
              rooms.isEmpty ? '没有可展示内容，加载下一页' : '加载更多',
              symbol: 'chevron.down',
              kind: 'button',
            )
          else if (pager != null)
            roomListRow(
              'end',
              rooms.isEmpty ? '当前分区暂无可用推荐' : '已经到底了',
              kind: 'info',
            ),
        ],
        onEvent: (id, event, _) {
          if (event == 'refresh' || (event == 'tap' && id == 'refresh')) {
            _refresh();
          } else if (event == 'tap' && id == 'more') {
            unawaited(_load());
          } else if (event == 'tap' && id == 'retry') {
            unawaited(_load(refresh: _lastLoadWasRefresh));
          } else if (event == 'tap' &&
              rooms[id] != null &&
              _requestKey == _controller.currentRecommendationKey) {
            widget.onSelected(_controller.site, rooms[id]!.roomId);
          }
        },
      );
    });
  }
}
