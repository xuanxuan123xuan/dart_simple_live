import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_history_search.dart';
import 'package:simple_live_app/modules/live_room/widgets/native_room_list.dart';
import 'package:simple_live_app/services/db_service.dart';

class NativeLiveRoomHistory extends StatefulWidget {
  const NativeLiveRoomHistory({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onSelected,
    this.onBack,
    this.onAction,
    this.leadingItems = const [],
    this.fallbackHeader,
    this.addRoom = false,
  });

  final LiveRoomController controller;
  final VoidCallback onClose;
  final void Function(History, Site) onSelected;
  final VoidCallback? onBack;
  final void Function(String, String, Object?)? onAction;
  final List<Map<String, Object>> leadingItems;
  final Widget? fallbackHeader;
  final bool addRoom;

  @override
  State<NativeLiveRoomHistory> createState() => _NativeLiveRoomHistoryState();
}

class _NativeLiveRoomHistoryState extends State<NativeLiveRoomHistory> {
  static const _searchHint = '搜索主播、房间号或平台';
  final _query = ''.obs;
  late final TextEditingController _fallbackSearch;
  late final StreamSubscription<dynamic> _historySubscription;
  late final Widget _fallbackList;
  List<History> _histories = [];
  History? _pendingDelete;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    final db = DBService.instance;
    _histories = db.getHistores();
    _fallbackSearch = TextEditingController();
    _historySubscription = db.historyBox.watch().listen((_) => _reload());
    _fallbackList = Builder(
      builder: (_) => widget.controller.buildHistorySelection(
        onClose: () {},
        onSelected: (item, site) => widget.onSelected(item, site),
        searchQuery: () => _query.value,
        excludeCurrent: widget.addRoom,
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_historySubscription.cancel());
    _fallbackSearch.dispose();
    super.dispose();
  }

  void _reload() {
    if (mounted) setState(() => _histories = DBService.instance.getHistores());
  }

  void _search(String value) {
    if (_query.value == value) return;
    setState(() => _query.value = value);
    if (_fallbackSearch.text != value) _fallbackSearch.text = value;
  }

  bool _isCurrent(History item) =>
      widget.controller.site.id == item.siteId &&
      widget.controller.roomId == item.roomId;

  void _cancelDelete() {
    if (!_deleting) setState(() => _pendingDelete = null);
  }

  Future<void> _delete(History item) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      await DBService.instance.historyBox.delete(item.id);
      if (mounted) {
        setState(() {
          _pendingDelete = null;
          _histories = DBService.instance.getHistores();
        });
      }
    } catch (_) {
      if (mounted) SmartDialog.showToast('删除记录失败，请重试');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingDelete = _pendingDelete;
    final visible = {
      for (final item in _histories)
        if (matchesLiveRoomHistory(item, _query.value))
          'history:${item.id}': item,
    };
    return NativeRoomList(
      key: ValueKey(pendingDelete != null),
      title: pendingDelete != null
          ? '删除记录'
          : widget.addRoom
              ? '添加直播间'
              : '观看历史',
      onClose: widget.onClose,
      onBack: pendingDelete != null ? _cancelDelete : widget.onBack,
      backLabel: pendingDelete != null ? '返回观看历史' : '返回快捷入口',
      searchHint: pendingDelete == null ? _searchHint : null,
      searchText: pendingDelete == null ? _query.value : null,
      refreshable: pendingDelete == null,
      fallbackHeader: widget.fallbackHeader,
      fallback: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _fallbackSearch,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: _searchHint,
              ),
              onChanged: _search,
            ),
          ),
          Expanded(child: _fallbackList),
        ],
      ),
      items: pendingDelete != null
          ? [
              roomListRow('confirm', '确定要删除此记录吗？',
                  subtitle: pendingDelete.userName, kind: 'info'),
              roomListRow('delete', '删除记录',
                  symbol: 'trash',
                  kind: 'button',
                  destructive: true,
                  enabled: !_deleting),
              roomListRow('cancel', '取消', kind: 'button', enabled: !_deleting),
            ]
          : [
              ...widget.leadingItems,
              if (visible.isEmpty)
                roomListRow(
                  'empty',
                  _query.value.trim().isEmpty ? '暂无观看历史' : '没有匹配的观看历史',
                  kind: 'info',
                ),
              for (final entry in visible.entries)
                _historyRow(entry.key, entry.value),
            ],
      onEvent: (id, event, value) {
        if (event == 'search' && value is String) {
          _search(value);
        } else if (event == 'refresh') {
          _reload();
        } else if (event == 'tap' && id == 'delete' && pendingDelete != null) {
          unawaited(_delete(pendingDelete));
        } else if (event == 'tap' && id == 'cancel') {
          _cancelDelete();
        } else if (visible[id] case final item?) {
          final site = Sites.allSites[item.siteId];
          if (event == 'tap' &&
              site != null &&
              (!widget.addRoom || !_isCurrent(item))) {
            widget.onSelected(item, site);
          } else if (event == 'holdStart') {
            setState(() => _pendingDelete = item);
          }
        } else {
          widget.onAction?.call(id, event, value);
        }
      },
    );
  }

  Map<String, Object> _historyRow(String id, History item) {
    final site = Sites.allSites[item.siteId];
    final isCurrent = _isCurrent(item);
    return roomListRow(
      id,
      item.userName,
      subtitle:
          '${site?.name ?? item.siteId} · ${Utils.parseTime(item.updateTime)}',
      image: item.face,
      symbol: 'clock',
      selected: isCurrent,
      enabled: site != null && (!widget.addRoom || !isCurrent),
      holdLabel: '删除记录',
    );
  }
}
