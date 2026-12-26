part of 'follow_tag_manager.dart';

class _NativeFollowTags extends StatefulWidget {
  const _NativeFollowTags({
    required this.manager,
    required this.query,
    required this.fallback,
    this.users = const [],
    this.changes,
  });

  final FollowTagManager manager;
  final RxString query;
  final Widget fallback;
  final List<FollowUser> users;
  final RxMap<String, bool>? changes;

  @override
  State<_NativeFollowTags> createState() => _NativeFollowTagsState();
}

class _NativeFollowTagsState extends State<_NativeFollowTags> {
  bool _savingOrder = false;
  String? _sortError;

  FollowUserController get _controller => widget.manager.controller;

  Future<void> _move(FollowUserTag tag, int index) async {
    if (_savingOrder || widget.query.value.trim().isNotEmpty) return;
    final controller = _controller;
    final tags = controller.userTagList;
    final from = tags.indexWhere((item) => item.id == tag.id);
    if (from < 0 || from == index || index < 0 || index >= tags.length) return;
    setState(() {
      _savingOrder = true;
      _sortError = null;
    });
    try {
      await FollowService.instance.reorderFollowTags(from, index);
    } catch (error) {
      if (mounted) setState(() => _sortError = '保存排序失败，请重试');
      if (!controller.isClosed) controller.handleError(error);
    } finally {
      if (mounted) setState(() => _savingOrder = false);
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final changes = widget.changes;
        final picking = changes != null;
        final title = picking ? '设置标签' : '标签管理';
        final search = widget.query.value;
        final query = search.trim().toLowerCase();
        final allTags = _controller.userTagList;
        final tags = {
          for (final tag in allTags)
            if (tag.tag.toLowerCase().contains(query)) 'tag:${tag.id}': tag,
        };
        final counts = <String, int>{};
        for (final user
            in picking ? widget.users : FollowService.instance.followList) {
          for (final name in user.tagNames) {
            counts.update(name, (count) => count + 1, ifAbsent: () => 1);
          }
        }
        bool? choice(String name) {
          if (changes?.containsKey(name) == true) return changes![name];
          final count = counts[name] ?? 0;
          if (count == 0) return false;
          return count == widget.users.length ? true : null;
        }

        final rows = <Map<String, Object>>[
          if (_sortError case final error?)
            {'id': 'sortError', 'kind': 'info', 'label': error},
          if (tags.isEmpty)
            {
              'id': 'empty',
              'kind': 'info',
              'label': query.isEmpty ? '暂无标签' : '没有匹配的标签',
            },
          for (final entry in tags.entries)
            {
              'id': entry.key,
              'label': entry.value.tag,
              if (picking) ...{
                'kind': 'check',
                if (choice(entry.value.tag) case final selected?)
                  'value': selected,
                if ((counts[entry.value.tag] ?? 0) > 0 &&
                    counts[entry.value.tag]! < widget.users.length)
                  'subtitle':
                      '${counts[entry.value.tag]} / ${widget.users.length} 人已使用',
              } else ...{
                'subtitle': '${counts[entry.value.tag] ?? 0} 人',
                'reorder': query.isEmpty && tags.length > 1 && !_savingOrder,
                'actions': [
                  {
                    'id': 'edit:${entry.key}',
                    'label': '编辑',
                    'symbol': 'pencil',
                  },
                  {
                    'id': 'delete:${entry.key}',
                    'label': '删除',
                    'symbol': 'trash',
                    'destructive': true,
                  },
                ],
              },
            },
        ];
        return IosNativeList(
          title: title,
          searchHint: '搜索标签',
          searchText: search,
          glass: true,
          dark: Theme.of(context).brightness == Brightness.dark,
          items: rows,
          actions: [
            {
              'id': 'close',
              'label': picking ? '取消' : '完成',
            },
            const {'id': 'new', 'label': '新建标签', 'symbol': 'plus'},
            if (picking) {'id': 'save', 'label': '保存'},
          ],
          onEvent: (id, event, value) async {
            if (!context.mounted || _controller.isClosed) return;
            if (event == 'search' && value is String) {
              widget.query.value = value;
              return;
            }
            if (event == 'tap') {
              switch (id) {
                case 'close':
                  Navigator.of(context).pop();
                  return;
                case 'save':
                  Navigator.of(context).pop(true);
                  return;
                case 'new':
                  final name = await widget.manager._edit(context);
                  if (mounted && name != null) {
                    widget.query.value = '';
                    if (changes != null) changes[name] = true;
                  }
                  return;
              }
              if (id.startsWith('delete:')) {
                final tag = tags[id.substring('delete:'.length)];
                if (tag != null) {
                  await widget.manager._delete(tag, counts[tag.tag] ?? 0);
                }
                return;
              }
              if (id.startsWith('edit:')) {
                final tag = tags[id.substring('edit:'.length)];
                if (tag != null && context.mounted) {
                  await widget.manager._edit(context, tag);
                }
                return;
              }
            }
            final tag = tags[id];
            if (tag == null) return;
            if (picking && (event == 'tap' || event == 'change')) {
              changes[tag.tag] =
                  value is bool ? value : choice(tag.tag) != true;
            } else if (event == 'tap' && context.mounted) {
              await widget.manager._edit(context, tag);
            } else if (event == 'move' && value is int) {
              await _move(tag, value);
            }
          },
          fallback: Material(
            child: Column(
              children: [
                ListTile(
                  title: Text(title),
                  trailing: CloseButton(onPressed: Navigator.of(context).pop),
                ),
                Expanded(child: widget.fallback),
              ],
            ),
          ),
        );
      });
}
