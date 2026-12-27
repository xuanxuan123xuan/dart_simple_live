import 'dart:async';

import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

typedef IosListEvent = void Function(String id, String event, Object? value);

/// One native table per page. Item identity is independent of its position,
/// so edits, swipes and held fingers survive updates to the surrounding rows.
class IosNativeList extends StatelessWidget {
  const IosNativeList({
    super.key,
    required this.fallback,
    required this.items,
    required this.onEvent,
    this.title,
    this.searchHint,
    this.searchText,
    this.refreshable = false,
    this.refreshing = false,
    this.grouped = true,
    this.dark = false,
    this.bottomInset = 0,
    this.actions = const [],
  });

  static bool get available => IosPanel.available;

  /// Skip row serialization before constructing a list, including while
  /// the navigation handshake is still pending.
  static bool get preferFlutter => IosNativeTabs.navigationOnly;
  final Widget fallback;
  final List<Map<String, Object>> items;
  final List<Map<String, Object>> actions;
  final IosListEvent onEvent;
  final String? title, searchHint, searchText;
  final bool refreshable, refreshing, dark;
  final bool grouped;
  final double bottomInset;

  @override
  Widget build(BuildContext context) => AdaptiveBar.content(
        fallback: fallback,
        native: LayoutBuilder(builder: (context, bounds) {
          if (!bounds.hasBoundedHeight || !bounds.hasBoundedWidth) {
            return fallback;
          }
          final theme = Theme.of(context);
          // The route owns the shape. A list never needs to sample the video
          // behind it, even when presented as a floating sheet.
          final panel = ModalRoute.of(context) is _ListRoute;
          final background =
              panel ? theme.cardColor : theme.scaffoldBackgroundColor;
          return NativeTopBar(
            // UITableView.Style is fixed at construction.
            key: ValueKey(grouped),
            back: false,
            dark: dark,
            control: NativeInlineControl({
              'kind': 'list',
              'items': items,
              'actions': actions,
              if (title != null) 'title': title!,
              if (searchHint != null) 'searchHint': searchHint!,
              if (searchText != null) 'searchText': searchText!,
              'refreshable': refreshable,
              'refreshing': refreshing,
              'panel': panel,
              'grouped': grouped,
              'background': background.withAlpha(255).toARGB32(),
              'accent': theme.colorScheme.primary.toARGB32(),
              'bottomInset': bottomInset,
              'contrast': MediaQuery.highContrastOf(context),
            }, (action, args, box) {
              final id = args['row'];
              final event = args['type'];
              if (action != 'list' || id is! String || event is! String) return;
              final value = args['value'];
              if (id.isEmpty) {
                if (!(event == 'search' &&
                        searchHint != null &&
                        value is String ||
                    event == 'refresh' && refreshable && !refreshing)) {
                  return;
                }
              } else if (event != 'holdEnd' && event != 'holdCancel') {
                final row = items.where((item) => item['id'] == id).firstOrNull;
                if (row == null) {
                  if (event != 'tap') return;
                  bool matches(Object? item) =>
                      item is Map &&
                      item['id'] == id &&
                      item['enabled'] != false;
                  if (!actions.any(matches) &&
                      !items.any((item) =>
                          item['enabled'] != false &&
                          item['actions'] is List &&
                          (item['actions'] as List).any(matches))) {
                    return;
                  }
                } else {
                  if (row['enabled'] == false) return;
                  final kind = row['kind'] ?? 'option';
                  final valid = switch (event) {
                    'tap' => kind == 'button' || kind == 'option',
                    'holdStart' => row['hold'] == true,
                    'move' =>
                      row['reorder'] == true && value is int && value >= 0,
                    'submit' => kind == 'text' &&
                        value is String &&
                        row['readOnly'] != true &&
                        args['textRevision'] == row['textRevision'],
                    'change' => switch (kind) {
                        'toggle' || 'check' => value is bool,
                        'segments' => value is int &&
                            value >= 0 &&
                            row['labels'] is List &&
                            value < (row['labels'] as List).length,
                        'slider' => value is num && value.isFinite,
                        'text' => value is String &&
                            row['readOnly'] != true &&
                            args['textRevision'] == row['textRevision'],
                        _ => false,
                      },
                    _ => false,
                  };
                  if (!valid) return;
                }
              }
              onEvent(id, event, value);
            }, height: bounds.maxHeight, eager: true),
          );
        }),
      );
}

/// An in-engine popup keeps the video preview above the native table. Only
/// UIKit draws the panel; the navigator owns barrier, keyboard and back.
abstract final class IosListPanel {
  static Future<T?> show<T>(
    BuildContext context, {
    required Widget child,
    String? tag,
    bool side = false,
    double width = 420,
    double heightFactor = .8,
  }) {
    final route = _ListRoute<T>(child, side, width, heightFactor,
        MaterialLocalizations.of(context).modalBarrierDismissLabel);
    final result = Navigator.of(context, rootNavigator: true).push<T>(route);
    if (tag != null) IosPanel.trackList(tag, route);
    return result;
  }
}

class _ListRoute<T> extends PopupRoute<T> {
  _ListRoute(
      this.child, this.side, this.width, this.heightFactor, this.barrierLabel);
  final Widget child;
  final bool side;
  final double width, heightFactor;
  @override
  final String barrierLabel;
  Timer? _guard;
  bool _dismissible = false;
  @override
  bool get barrierDismissible => _dismissible;
  @override
  Color get barrierColor => Colors.black26;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 240);

  @override
  void install() {
    super.install();
    _guard = Timer(const Duration(seconds: 1), () {
      _dismissible = true;
      changedInternalState();
    });
  }

  @override
  void dispose() {
    _guard?.cancel();
    super.dispose();
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: SafeArea(
          minimum: const EdgeInsets.all(8),
          child: Align(
            alignment: side ? Alignment.centerRight : Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: side ? 1 : heightFactor,
              child: SizedBox(
                width: side ? width : 600,
                child: Material(type: MaterialType.transparency, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final offset = side ? const Offset(1, 0) : const Offset(0, 1);
    return SlideTransition(
        position: animation.drive(Tween(begin: offset, end: Offset.zero)
            .chain(CurveTween(curve: Curves.easeOutCubic))),
        child: child);
  }
}
