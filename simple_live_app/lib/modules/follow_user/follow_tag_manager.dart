import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/services/follow_service.dart';

class FollowTagManager extends StatelessWidget {
  const FollowTagManager({super.key, required this.controller});

  final FollowUserController controller;

  static void show(FollowUserController controller) {
    Utils.showBottomSheet(
      title: '标签管理',
      maxHeightFactor: .7,
      child: FollowTagManager(controller: controller),
    );
  }

  void _edit(BuildContext context, [FollowUserTag? tag]) {
    Utils.showDialogSafe(
      context: context,
      builder: (_) => _TagEditor(controller: controller, tag: tag),
    );
  }

  Future<void> _delete(FollowUserTag tag, int count) async {
    final confirmed = await Utils.showAlertDialog(
      '确定删除「${tag.tag}」吗？该标签下的 $count 位主播将移回「全部」，不会取消关注。',
      title: '删除标签',
      confirm: '删除',
    );
    if (!confirmed) return;
    try {
      await controller.removeTag(tag);
    } catch (error) {
      controller.handleError(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Obx(() {
      final tags = controller.userTagList.toList();
      final counts = <String, int>{};
      for (final user in FollowService.instance.followList) {
        counts[user.tag] = (counts[user.tag] ?? 0) + 1;
      }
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
          if (tags.isEmpty)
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
                onReorder: (from, to) async {
                  if (to > from) to--;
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
                          enabled: tags.length > 1,
                          index: index,
                          child: Container(
                            width: 48,
                            height: 48,
                            color: Colors.transparent,
                            child: Icon(
                              tags.length > 1
                                  ? Icons.drag_handle
                                  : Icons.label_outline,
                              color: colors.onSurfaceVariant,
                              semanticLabel: tags.length > 1 ? '拖动排序' : null,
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
          if (tags.length > 1 && MediaQuery.sizeOf(context).height >= 400)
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
      if (mounted && ModalRoute.of(context)!.isCurrent) Navigator.pop(context);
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
    final height = MediaQuery.sizeOf(context).height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * .9, maxWidth: 400),
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.tag == null ? '新建标签' : '编辑标签',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              TextFormField(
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
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                      onPressed: _saving ? null : _save,
                      child: const Text('保存')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
