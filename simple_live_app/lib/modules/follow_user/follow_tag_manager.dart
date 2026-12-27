import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

part 'native_follow_tags.dart';

class FollowTagManager extends StatelessWidget {
  const FollowTagManager({super.key, required this.controller});

  final FollowUserController controller;

  static void show(FollowUserController controller) {
    final manager = FollowTagManager(controller: controller);
    final context = Get.context;
    if (context != null && IosNativeList.available) {
      IosListPanel.show<void>(
        context,
        heightFactor: .7,
        child: _NativeFollowTags(
          manager: manager,
          query: ''.obs,
          fallback: manager,
        ),
      );
      return;
    }
    final query = ''.obs;
    Utils.showBottomSheet(
      title: '标签管理',
      maxHeightFactor: .7,
      avoidKeyboard: IosNativeList.preferFlutter,
      child: IosNativeList.preferFlutter
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  decoration: const InputDecoration(
                      labelText: '搜索标签', prefixIcon: Icon(Icons.search)),
                  onChanged: (value) =>
                      query.value = value.trim().toLowerCase(),
                ),
              ),
              Flexible(
                  child: Builder(
                builder: (context) => manager._buildTags(context, query),
              )),
            ])
          : manager,
    );
  }

  Future<String?> _edit(BuildContext context, [FollowUserTag? tag]) async {
    var draft = tag?.tag ?? '';
    var message = '';
    while (IosPanel.available) {
      final result = await IosPanel.show(
        title: tag == null ? '新建标签' : '编辑标签',
        message: message,
        kind: 'form',
        items: [
          {
            'id': 'name',
            'kind': 'text',
            'label': '标签名称',
            'placeholder': '最多 8 个字符',
            'value': draft,
          }
        ],
        actions: [
          {'id': 'save', 'label': '保存'}
        ],
        validate: (values) => controller
            .validateTagName(values['name'] as String? ?? '', editing: tag),
      );
      if (!context.mounted || controller.isClosed) return null;
      if (!result.handled) break;
      if (result.action != 'save') return null;
      draft = result.values['name'] as String? ?? draft;
      try {
        await controller.saveTag(draft, editing: tag);
        return draft.trim();
      } catch (_) {
        if (!context.mounted || controller.isClosed) return null;
        message = '保存失败，请重试';
      }
    }
    if (!context.mounted) return null;
    return Utils.showDialogSafe<String>(
      context: context,
      builder: (_) => _TagEditor(controller: controller, tag: tag),
    );
  }

  Future<void> pickFor(FollowUser user) => pickForItems([user]);

  Future<void> pickForItems(List<FollowUser> users) async {
    if (users.isEmpty) return;
    final changes = <String, bool>{}.obs;
    final query = ''.obs;
    final picker = Builder(
        builder: (context) => Obx(() {
              final tags = controller.userTagList
                  .where((tag) =>
                      tag.tag.toLowerCase().contains(query.value.toLowerCase()))
                  .toList();
              return Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: const InputDecoration(
                          labelText: '搜索标签', prefixIcon: Icon(Icons.search)),
                      onChanged: (value) => query.value = value,
                    )),
                Flexible(
                    child: ListView(shrinkWrap: true, children: [
                  for (final tag in tags)
                    Builder(builder: (context) {
                      final count = users
                          .where((user) => user.tagNames.contains(tag.tag))
                          .length;
                      final bool? initial = count == 0
                          ? false
                          : count == users.length
                              ? true
                              : null;
                      final value = changes.containsKey(tag.tag)
                          ? changes[tag.tag]
                          : initial;
                      return CheckboxListTile(
                        title: Text(tag.tag),
                        value: value,
                        tristate: true,
                        subtitle: initial == null
                            ? Text('$count / ${users.length} 人已使用')
                            : null,
                        onChanged: (_) => changes[tag.tag] = value != true,
                      );
                    }),
                ])),
                OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('新建标签'),
                          onPressed: () async {
                            final name = await _edit(context);
                            if (name != null) {
                              query.value = '';
                              changes[name] = true;
                            }
                          }),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('保存')),
                    ]),
              ]);
            }));
    final context = Get.context;
    final saved = context != null && IosNativeList.available
        ? await IosListPanel.show<bool>(
            context,
            heightFactor: .7,
            child: _NativeFollowTags(
              manager: this,
              query: query,
              users: users,
              changes: changes,
              fallback: picker,
            ),
          )
        : await Utils.showBottomSheet<bool>(
            title: '设置标签',
            maxHeightFactor: .7,
            avoidKeyboard: true,
            child: picker,
          );
    if (saved != true || changes.isEmpty || controller.isClosed) return;
    try {
      await FollowService.instance.editFollowTags(users,
          add: changes.entries.where((e) => e.value).map((e) => e.key),
          remove: changes.entries.where((e) => !e.value).map((e) => e.key));
      controller.filterData();
    } catch (error) {
      controller.handleError(error);
    }
  }

  Future<void> _delete(FollowUserTag tag, int count) async {
    final confirmed = await Utils.showAlertDialog(
      '确定删除「${tag.tag}」吗？将从 $count 位主播移除该标签，不会取消关注。',
      title: '删除标签',
      confirm: '删除',
    );
    if (!confirmed || controller.isClosed) return;
    try {
      await controller.removeTag(tag);
    } catch (error) {
      controller.handleError(error);
    }
  }

  @override
  Widget build(BuildContext context) => _buildTags(context, null);

  Widget _buildTags(BuildContext context, RxString? query) {
    final theme = Theme.of(context);
    // Only changes to follows should rescan tag membership. Typing in
    // the filter just selects from the tags in the inner observer.
    return Obx(() {
      final counts = <String, int>{};
      for (final user in FollowService.instance.followList) {
        for (final tag in user.tagNames) {
          counts[tag] = (counts[tag] ?? 0) + 1;
        }
      }
      return _tagRows(context, query, theme, counts);
    });
  }

  Widget _tagRows(BuildContext context, RxString? query, ThemeData theme,
      Map<String, int> counts) {
    final colors = theme.colorScheme;
    return Obx(() {
      final filter = query?.value ?? '';
      final all = controller.userTagList;
      final tags = filter.isEmpty
          ? all.toList()
          : all.where((tag) => tag.tag.toLowerCase().contains(filter)).toList();
      // Filtered indices are not positions in the persistent tag order.
      final canReorder = filter.isEmpty && tags.length > 1;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          TextButton.icon(
            style: TextButton.styleFrom(
              alignment: Alignment.centerLeft,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: () => _edit(context),
            icon: const Icon(Icons.add),
            label: const Text('新建标签'),
          ),
          const Divider(height: 1),
          if (tags.isEmpty && filter.isNotEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('没有匹配的标签', textAlign: TextAlign.center),
            )
          else if (tags.isEmpty)
            const Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                child: Text('暂无标签。新建后，长按关注页的主播即可设置标签。',
                    textAlign: TextAlign.center),
              ),
            )
          else
            Flexible(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                primary: false,
                buildDefaultDragHandles: false,
                itemCount: tags.length,
                onReorderItem: (from, to) async {
                  if (!canReorder || query?.value.isNotEmpty == true) return;
                  try {
                    await FollowService.instance.reorderFollowTags(from, to);
                  } catch (error) {
                    controller.handleError(error);
                  }
                },
                itemBuilder: (context, index) {
                  final tag = tags[index];
                  final count = counts[tag.tag] ?? 0;
                  return Padding(
                    key: ValueKey(tag.id),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          enabled: canReorder,
                          index: index,
                          child: Container(
                            width: 48,
                            height: 48,
                            color: Colors.transparent,
                            child: Icon(
                              canReorder
                                  ? Icons.drag_handle
                                  : Icons.label_outline,
                              color: colors.onSurfaceVariant,
                              semanticLabel: canReorder ? '拖动排序' : null,
                            ),
                          ),
                        ),
                        Expanded(
                            child: Text(tag.tag,
                                maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const SizedBox(width: 6),
                        Text('$count 人', style: theme.textTheme.bodySmall),
                        IconButton(
                          tooltip: '编辑标签',
                          onPressed: () => _edit(context, tag),
                          icon: const Icon(Icons.edit_outlined, size: 20),
                        ),
                        IconButton(
                          tooltip: '删除标签',
                          onPressed: () => _delete(tag, count),
                          icon: Icon(Icons.delete_outline,
                              size: 21, color: colors.error),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          if (canReorder && MediaQuery.sizeOf(context).height >= 400)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text('拖动左侧手柄调整标签顺序',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall),
            ),
        ],
      );
    });
  }
}

class _TagEditor extends StatefulWidget {
  const _TagEditor({required this.controller, this.tag});

  final FollowUserController controller;
  final FollowUserTag? tag;

  @override
  State<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<_TagEditor> {
  late String _name = widget.tag?.tag ?? '';
  String? _error;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    final error = widget.controller.validateTagName(_name, editing: widget.tag);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.controller.saveTag(_name, editing: widget.tag);
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        Navigator.pop(context, _name.trim());
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 400),
      title: Text(widget.tag == null ? '新建标签' : '编辑标签'),
      content: TextFormField(
        autofocus: true,
        initialValue: _name,
        maxLength: 8,
        enabled: !_saving,
        decoration: InputDecoration(
          labelText: '标签名称',
          border: const OutlineInputBorder(),
          errorText: _error,
        ),
        onChanged: (value) {
          _name = value;
          if (_error != null) setState(() => _error = null);
        },
        onFieldSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
