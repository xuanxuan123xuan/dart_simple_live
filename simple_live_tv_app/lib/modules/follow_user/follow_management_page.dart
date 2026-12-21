import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/app_focus_node.dart';
import 'package:simple_live_tv_app/app/app_style.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/app/utils.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';
import 'package:simple_live_tv_app/widgets/app_scaffold.dart';
import 'package:simple_live_tv_app/widgets/button/highlight_button.dart';

/// Bulk management is independent of multi-room selection and keeps selections
/// across pages and filter changes.
class FollowManagementPage extends StatefulWidget {
  const FollowManagementPage({super.key});

  @override
  State<FollowManagementPage> createState() => _FollowManagementPageState();
}

class _FollowManagementPageState extends State<FollowManagementPage> {
  final service = FollowUserService.instance;
  final selected = <String>{};
  final nodes = <String, AppFocusNode>{};
  AppFocusNode node(String key) => nodes.putIfAbsent(key, AppFocusNode.new);

  @override
  void dispose() {
    for (final node in nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  List<FollowUser> get selectedUsers =>
      service.allList.where((user) => selected.contains(user.id)).toList();

  Future<void> search() async {
    final result = await Utils.showEditTextDialog(service.searchKeyword.value,
        title: '搜索主播', hintText: '主播名称', confirm: '搜索', validate: (_) => true);
    if (result != null) service.setSearchKeyword(result);
  }

  Future<void> chooseSort() async {
    final labels = ['默认排序', '关注时间', '名称', '平台', '直播状态', '最近观看'];
    final result = await Get.dialog<TvFollowSort>(SimpleDialog(
      title: const Text('排序'),
      children: [
        for (final value in TvFollowSort.values)
          SimpleDialogOption(
              onPressed: () => Get.back(result: value),
              child: Text(
                  '${service.followSort.value == value ? '✓ ' : ''}${labels[value.index]}'))
      ],
    ));
    if (result != null) service.setFollowSort(result);
  }

  Future<void> chooseFilter() async {
    final result = await Get.dialog<String>(
        SimpleDialog(title: const Text('按标签筛选'), children: [
      SimpleDialogOption(
          onPressed: () => Get.back(result: ''), child: const Text('全部')),
      for (final tag in service.availableTags)
        SimpleDialogOption(
            onPressed: () => Get.back(result: tag), child: Text(tag)),
    ]));
    if (result != null) service.setTagFilter(result);
  }

  Future<void> manageTags() async {
    final tag = await Get.dialog<String>(SimpleDialog(
      title: const Text('管理标签'),
      children: [
        if (service.availableTags.isEmpty)
          const Padding(
              padding: EdgeInsets.all(16), child: Text('暂无标签，请先给关注添加标签')),
        for (final tag in service.availableTags)
          SimpleDialogOption(
              onPressed: () => Get.back(result: tag), child: Text(tag)),
      ],
    ));
    if (tag == null) return;
    final action =
        await Get.dialog<String>(SimpleDialog(title: Text(tag), children: [
      SimpleDialogOption(
          onPressed: () => Get.back(result: 'rename'),
          child: const Text('重命名')),
      SimpleDialogOption(
          onPressed: () => Get.back(result: 'delete'),
          child: const Text('删除标签')),
    ]));
    final users =
        service.allList.where((user) => user.tagNames.contains(tag)).toList();
    if (action == 'rename') {
      final name = await Utils.showEditTextDialog(tag,
          title: '重命名标签',
          confirm: '保存',
          validate: (value) =>
              value.trim().isNotEmpty &&
              value.trim().characters.length <= 8 &&
              (value.trim() == tag ||
                  !service.availableTags.contains(value.trim())));
      if (name == null ||
          name.trim() == tag ||
          name.trim().isEmpty ||
          name.trim().characters.length > 8 ||
          service.availableTags.contains(name.trim())) {
        return;
      }
      await service.editFollowTags(users, add: [name.trim()], remove: [tag]);
      if (service.selectedTag.value == tag) service.setTagFilter(name.trim());
    } else if (action == 'delete' &&
        await Utils.showAlertDialog('确定从 ${users.length} 位主播移除「$tag」吗？',
            title: '删除标签')) {
      await service.editFollowTags(users, remove: [tag]);
      if (service.selectedTag.value == tag) service.setTagFilter('');
    }
    if (mounted) setState(() {});
  }

  Future<void> editTags() async {
    final users = selectedUsers;
    if (users.isEmpty) return;
    await Get.dialog<void>(_TagPicker(users: users, service: service));
    if (mounted) setState(() {});
  }

  Future<void> unfollow() async {
    final users = selectedUsers;
    if (users.isEmpty) return;
    if (!await Utils.showAlertDialog('确定取消关注选中的 ${users.length} 个主播吗？',
        title: '批量取消关注')) {
      return;
    }
    await service.batchUnfollow(users);
    if (mounted) {
      setState(() => selected.removeAll(users.map((user) => user.id)));
    }
  }

  Widget button(String id, String text, IconData icon, VoidCallback action,
          {bool autofocus = false}) =>
      HighlightButton(
          focusNode: node(id),
          text: text,
          iconData: icon,
          onTap: action,
          autofocus: autofocus);

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
        child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: Column(children: [
              AppStyle.vGap24,
              Padding(
                  padding: EdgeInsets.symmetric(horizontal: 48.w),
                  child: Row(children: [
                    button('back', '返回', Icons.arrow_back, Get.back,
                        autofocus: true),
                    AppStyle.hGap24,
                    Text('关注管理',
                        style:
                            AppStyle.titleStyleWhite.copyWith(fontSize: 36.w)),
                    const Spacer(),
                    Text('已选 ${selected.length}',
                        style: AppStyle.subTextStyleWhite),
                  ])),
              AppStyle.vGap16,
              Padding(
                  padding: EdgeInsets.symmetric(horizontal: 48.w),
                  child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Obx(() => Row(children: [
                            button('search', '搜索', Icons.search, search),
                            AppStyle.hGap12,
                            button(
                                'filter',
                                service.selectedTag.value.isEmpty
                                    ? '标签：全部'
                                    : '标签：${service.selectedTag.value}',
                                Icons.label_outline,
                                chooseFilter),
                            AppStyle.hGap12,
                            button('sort', '排序', Icons.sort, chooseSort),
                            AppStyle.hGap12,
                            button(
                                'all',
                                '全选结果',
                                Icons.select_all,
                                () => setState(() => selected.addAll(service
                                    .filteredFollowUsers
                                    .map((user) => user.id)))),
                            AppStyle.hGap12,
                            button(
                                'invert',
                                '反选结果',
                                Icons.flip,
                                () => setState(() {
                                      for (final user
                                          in service.filteredFollowUsers) {
                                        if (!selected.remove(user.id)) {
                                          selected.add(user.id);
                                        }
                                      }
                                    })),
                          ])))),
              AppStyle.vGap12,
              Padding(
                  padding: EdgeInsets.symmetric(horizontal: 48.w),
                  child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        button('tags', '编辑标签', Icons.label_outline, editTags),
                        AppStyle.hGap12,
                        button(
                            'manage-tags', '管理标签', Icons.settings, manageTags),
                        AppStyle.hGap12,
                        button('special', '设为特别关注', Icons.star, () async {
                          await service.batchSpecial(selectedUsers, true);
                        }),
                        AppStyle.hGap12,
                        button('normal', '取消特别关注', Icons.star_border, () async {
                          await service.batchSpecial(selectedUsers, false);
                        }),
                        AppStyle.hGap12,
                        button('delete', '取消关注', Icons.person_remove, unfollow),
                        AppStyle.hGap12,
                        button('clear', '清空选择', Icons.clear,
                            () => setState(selected.clear)),
                      ]))),
              AppStyle.vGap16,
              Expanded(child: Obx(() {
                final items = service.filteredFollowUsers;
                if (items.isEmpty) {
                  return Center(
                      child:
                          Text('没有符合条件的关注', style: AppStyle.subTextStyleWhite));
                }
                return ListView.builder(
                    padding: EdgeInsets.symmetric(horizontal: 48.w),
                    itemCount: items.length,
                    itemBuilder: (_, index) {
                      final item = items[index];
                      final subtitle =
                          '${Sites.allSites[item.siteId]?.name ?? item.siteId} · ${item.isSpecialFollow ? '特别关注' : '普通关注'}${item.tagNames.isEmpty ? '' : ' · ${item.tagNames.join('、')}'}';
                      return Padding(
                          padding: EdgeInsets.only(bottom: 8.w),
                          child: HighlightButton(
                            focusNode: node('user:${item.id}'),
                            iconData: selected.contains(item.id)
                                ? Icons.check_box
                                : Icons.check_box_outline_blank,
                            text: '${item.userName}  $subtitle',
                            onTap: () => setState(() {
                              if (!selected.remove(item.id)) {
                                selected.add(item.id);
                              }
                            }),
                          ));
                    });
              })),
            ])));
  }
}

class _TagPicker extends StatefulWidget {
  const _TagPicker({required this.users, required this.service});
  final List<FollowUser> users;
  final FollowUserService service;
  @override
  State<_TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<_TagPicker> {
  final changes = <String, bool>{};
  final created = <String>{};
  String query = '';
  bool saving = false;
  final searchController = TextEditingController();

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tags = {...widget.service.availableTags, ...created}
        .where((tag) => tag.toLowerCase().contains(query.toLowerCase()))
        .toList()
      ..sort();
    return AlertDialog(
        title: Text('编辑标签（${widget.users.length} 人）'),
        content: SizedBox(
            width: 600.w,
            height: 480.w,
            child: Column(children: [
              TextField(
                  controller: searchController,
                  decoration: const InputDecoration(labelText: '搜索标签'),
                  onChanged: (value) => setState(() => query = value)),
              Expanded(
                  child: ListView(children: [
                for (final tag in tags)
                  Builder(builder: (context) {
                    final count = widget.users
                        .where((user) => user.tagNames.contains(tag))
                        .length;
                    final bool? initial = count == 0
                        ? false
                        : count == widget.users.length
                            ? true
                            : null;
                    final bool? current =
                        changes.containsKey(tag) ? changes[tag] : initial;
                    return CheckboxListTile(
                        title: Text(tag),
                        subtitle: initial == null
                            ? Text('$count / ${widget.users.length} 人已使用')
                            : null,
                        tristate: true,
                        value: current,
                        onChanged: (_) =>
                            setState(() => changes[tag] = current != true));
                  })
              ])),
            ])),
        actions: [
          TextButton(
              onPressed: () async {
                final name = await Utils.showEditTextDialog('',
                    title: '新建标签',
                    hintText: '标签名称（最多8个字符）',
                    confirm: '创建',
                    validate: (value) =>
                        value.trim().isNotEmpty &&
                        value.trim().characters.length <= 8);
                if (name != null &&
                    name.trim().isNotEmpty &&
                    name.trim().characters.length <= 8) {
                  setState(() {
                    final tag = name.trim();
                    created.add(tag);
                    changes[tag] = true;
                    query = '';
                  });
                }
              },
              child: const Text('新建标签')),
          TextButton(
              onPressed: saving ? null : () => Get.back(),
              child: const Text('取消')),
          FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setState(() => saving = true);
                      await widget.service.editFollowTags(widget.users,
                          add: changes.entries
                              .where((entry) => entry.value)
                              .map((entry) => entry.key)
                              .toList(),
                          remove: changes.entries
                              .where((entry) => !entry.value)
                              .map((entry) => entry.key)
                              .toList());
                      if (context.mounted) Get.back();
                    },
              child: const Text('保存')),
        ]);
  }
}
