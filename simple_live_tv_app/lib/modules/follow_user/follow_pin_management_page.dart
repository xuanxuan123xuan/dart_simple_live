import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_tv_app/app/app_focus_node.dart';
import 'package:simple_live_tv_app/app/app_style.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/app/utils.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';
import 'package:simple_live_tv_app/widgets/app_scaffold.dart';
import 'package:simple_live_tv_app/widgets/button/highlight_button.dart';

class FollowPinManagementPage extends StatefulWidget {
  const FollowPinManagementPage({super.key});

  @override
  State<FollowPinManagementPage> createState() =>
      _FollowPinManagementPageState();
}

class _FollowPinManagementPageState extends State<FollowPinManagementPage> {
  final AppFocusNode _backFocusNode = AppFocusNode();
  final AppFocusNode _addFocusNode = AppFocusNode();
  final Map<String, AppFocusNode> _actionFocusNodes = {};

  @override
  void dispose() {
    _backFocusNode.dispose();
    _addFocusNode.dispose();
    for (final node in _actionFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  AppFocusNode _actionFocusNode(String key) {
    return _actionFocusNodes.putIfAbsent(key, AppFocusNode.new);
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      child: Column(
        children: [
          AppStyle.vGap32,
          Row(
            children: [
              AppStyle.hGap48,
              HighlightButton(
                focusNode: _backFocusNode,
                iconData: Icons.arrow_back,
                text: "返回",
                autofocus: true,
                onTap: Get.back,
              ),
              AppStyle.hGap24,
              Text(
                "管理置顶序列",
                style: AppStyle.titleStyleWhite.copyWith(
                  fontSize: 36.w,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              HighlightButton(
                focusNode: _addFocusNode,
                iconData: Icons.add,
                text: "添加主播",
                onTap: _showAddDialog,
              ),
              AppStyle.hGap48,
            ],
          ),
          AppStyle.vGap24,
          Text(
            "仅开播时按序置顶，移出序列不影响特别关注。",
            style: AppStyle.subTextStyleWhite,
          ),
          AppStyle.vGap16,
          Expanded(
            child: Obx(() {
              final items = FollowUserService.instance.pinnedFollowList;
              if (items.isEmpty) {
                return Center(
                  child: Text(
                    "还没有置顶主播",
                    style: AppStyle.titleStyleWhite,
                  ),
                );
              }
              return ListView.builder(
                findChildIndexCallback: (key) {
                  final index =
                      items.indexWhere((item) => ValueKey(item.id) == key);
                  return index < 0 ? null : index;
                },
                padding: EdgeInsets.fromLTRB(48.w, 0, 48.w, 32.w),
                itemCount: items.length,
                itemBuilder: (_, index) => _buildItem(items[index], index),
              );
            }),
          ),
        ],
      ),
    );
  }

  Future<void> _move(FollowUser item, int offset) async {
    await FollowUserService.instance.movePinnedFollow(item, offset);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final node = _actionFocusNode('${item.id}-${offset < 0 ? "up" : "down"}');
      final context = node.context;
      if (context == null || !node.hasFocus) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: offset < 0
            ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Widget _buildItem(FollowUser item, int index) {
    final prefix = item.id;
    return Container(
      key: ValueKey(item.id),
      margin: EdgeInsets.only(bottom: 16.w),
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: AppStyle.radius16,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72.w,
            child: Text(
              "${index + 1}",
              style: AppStyle.titleStyleWhite.copyWith(fontSize: 30.w),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.userName.isEmpty ? item.roomId : item.userName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppStyle.titleStyleWhite,
                ),
                AppStyle.vGap8,
                Text(
                  '${Sites.allSites[item.siteId]?.name ?? item.siteId} · '
                  '${item.isSpecialFollow ? "特别关注" : "普通关注"}',
                  style: AppStyle.subTextStyleWhite,
                ),
              ],
            ),
          ),
          HighlightButton(
            focusNode: _actionFocusNode('$prefix-up'),
            iconData: Icons.keyboard_arrow_up,
            text: "上移",
            onTap: () => _move(item, -1),
          ),
          AppStyle.hGap12,
          HighlightButton(
            focusNode: _actionFocusNode('$prefix-down'),
            iconData: Icons.keyboard_arrow_down,
            text: "下移",
            onTap: () => _move(item, 1),
          ),
          AppStyle.hGap12,
          HighlightButton(
            focusNode: _actionFocusNode('$prefix-remove'),
            iconData: Icons.remove_circle_outline,
            text: "移除",
            onTap: () async {
              await FollowUserService.instance.setPinnedFollow(item, false);
              if (mounted) _addFocusNode.requestFocus();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showAddDialog() async {
    final candidates = FollowUserService.instance.allList
        .where((item) => !item.inPinnedSequence)
        .toList(growable: false);
    if (candidates.isEmpty) {
      SmartDialog.showToast("没有可加入的关注主播");
      return;
    }
    await Utils.showSystemRightDialog(
      width: 720.w,
      child: Padding(
        padding: AppStyle.edgeInsetsA24,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text("加入置顶序列", style: AppStyle.titleStyleWhite),
            AppStyle.vGap16,
            SizedBox(
              height: 620.w,
              child: ListView.separated(
                itemCount: candidates.length,
                separatorBuilder: (_, __) => AppStyle.vGap12,
                itemBuilder: (_, index) {
                  final item = candidates[index];
                  return Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${item.userName.isEmpty ? item.roomId : item.userName} · '
                          '${Sites.allSites[item.siteId]?.name ?? item.siteId}'
                          '${item.isSpecialFollow ? " · 特别关注" : ""}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppStyle.textStyleWhite,
                        ),
                      ),
                      HighlightButton(
                        autofocus: index == 0,
                        focusNode: _actionFocusNode('add-${item.id}'),
                        iconData: Icons.push_pin_outlined,
                        text: "加入",
                        onTap: () async {
                          await FollowUserService.instance
                              .setPinnedFollow(item, true);
                          if (mounted && Get.isDialogOpen == true) Get.back();
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
