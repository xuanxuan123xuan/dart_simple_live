import 'package:flutter/material.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';

Map<String, Object> roomListRow(
  String id,
  String label, {
  String? section,
  String? subtitle,
  String? image,
  String? symbol,
  String? kind,
  String? holdLabel,
  Object? value,
  List<String>? labels,
  bool? enabled,
  bool? selected,
  bool? destructive,
}) =>
    {
      'id': id,
      'label': label,
      if (section != null) 'section': section,
      if (subtitle != null && subtitle.isNotEmpty) 'subtitle': subtitle,
      if (image != null && image.startsWith('asset://'))
        'asset': image.substring('asset://'.length)
      else if (image != null && image.isNotEmpty)
        'image': image.startsWith('//') ? 'https:$image' : image,
      if (symbol != null) 'symbol': symbol,
      if (kind != null) 'kind': kind,
      if (holdLabel != null) ...{'hold': true, 'holdLabel': holdLabel},
      if (value != null) 'value': value,
      if (labels != null) 'labels': labels,
      if (enabled != null) 'enabled': enabled,
      if (selected != null) 'selected': selected,
      if (destructive != null) 'destructive': destructive,
    };

class NativeRoomList extends StatelessWidget {
  const NativeRoomList({
    super.key,
    required this.title,
    required this.items,
    required this.onEvent,
    required this.onClose,
    required this.fallback,
    this.fallbackHeader,
    this.fallbackHasHeader = false,
    this.onBack,
    this.backLabel = '返回快捷入口',
    this.actions = const [],
    this.searchHint,
    this.searchText,
    this.refreshable = false,
    this.refreshing = false,
    this.loadMore = false,
  });

  final String title;
  final List<Map<String, Object>> items;
  final List<Map<String, Object>> actions;
  final void Function(String, String, Object?) onEvent;
  final VoidCallback onClose;
  final Widget fallback;
  final Widget? fallbackHeader;
  final bool fallbackHasHeader;
  final VoidCallback? onBack;
  final String backLabel;
  final String? searchHint;
  final String? searchText;
  final bool refreshable;
  final bool refreshing;
  final bool loadMore;

  @override
  Widget build(BuildContext context) {
    return IosNativeList(
      title: title,
      glass: true,
      dark: Theme.of(context).brightness == Brightness.dark,
      items: items,
      searchHint: searchHint,
      searchText: searchText,
      refreshable: refreshable,
      refreshing: refreshing,
      loadMore: loadMore,
      actions: [
        if (onBack != null)
          roomListRow('panel-back', backLabel, symbol: 'chevron.backward'),
        ...actions,
        roomListRow('panel-close', '关闭', symbol: 'xmark'),
      ],
      onEvent: (id, event, value) {
        if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
          return;
        }
        if (id == 'panel-close' && event == 'tap') {
          onClose();
        } else if (id == 'panel-back' && event == 'tap') {
          onBack?.call();
        } else {
          onEvent(id, event, value);
        }
      },
      fallback: fallbackHasHeader
          ? fallback
          : Material(
              child: Column(
                children: [
                  Row(
                    children: [
                      if (onBack != null)
                        IconButton(
                          tooltip: backLabel,
                          onPressed: onBack,
                          icon: const Icon(Icons.arrow_back),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 12),
                          child: Text(title,
                              style: Theme.of(context).textTheme.titleMedium),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: onClose,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (fallbackHeader != null) fallbackHeader!,
                  Expanded(child: fallback),
                ],
              ),
            ),
    );
  }
}
