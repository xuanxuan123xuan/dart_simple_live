part of 'danmu_shield_page.dart';

class _NativeDanmuShield extends StatefulWidget {
  const _NativeDanmuShield({required this.page, required this.fallback});

  final DanmuShieldPage page;
  final Widget fallback;

  @override
  State<_NativeDanmuShield> createState() => _NativeDanmuShieldState();
}

class _NativeDanmuShieldState extends State<_NativeDanmuShield> {
  String _search = '';

  DanmuShieldController get _controller => widget.page.controller;

  Future<void> _pickUserSite() async {
    final controller = _controller;
    final labels = {
      for (final site in controller.userShieldSiteIds)
        site: controller.settingsController.resolveShieldSiteLabel(site),
    };
    final current = controller.currentUserSiteId;
    final result = await IosPanel.show(title: '用户屏蔽平台', items: [
      for (final entry in labels.entries)
        {
          'id': entry.key,
          'label': entry.value,
          'selected': entry.key == current,
        },
    ]);
    if (!mounted || controller.isClosed) return;
    final selected = result.handled
        ? result.action
        : await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('用户屏蔽平台'),
              children: [
                for (final entry in labels.entries)
                  SimpleDialogOption(
                    onPressed: () => Navigator.of(context).pop(entry.key),
                    child: Text(entry.value),
                  ),
              ],
            ),
          );
    if (mounted && !controller.isClosed && labels.containsKey(selected)) {
      controller.setSelectedUserSite(selected!);
    }
  }

  Future<void> _addRule({String? siteId}) {
    final controller = _controller;
    final keyword = siteId == null;
    return DanmuShieldInputDialog(
      title: keyword ? '添加关键词' : '添加屏蔽用户名',
      description: keyword
          ? r'使用 /.../ 按正则表达式匹配，例如 /\d+/。'
          : controller.settingsController.resolveShieldSiteLabel(siteId),
      hintText: keyword ? '请输入关键词或正则表达式' : '请输入要屏蔽的用户名',
      emptyMessage: keyword ? '请输入关键词' : '请输入用户名',
      failureMessage: keyword ? '添加关键词失败' : '添加用户名失败',
      submitLabel: '添加',
      onSubmit: (value) async {
        if (!mounted || controller.isClosed) return false;
        final settings = controller.settingsController;
        if (keyword) {
          settings.addShieldList(value);
        } else {
          settings.addUserShieldList(value, siteId: siteId);
        }
        return true;
      },
    ).show();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final controller = _controller;
        final settings = controller.settingsController;
        final rows = <Map<String, Object>>[];
        final taps = <String, VoidCallback>{};
        final changes = <String, ValueChanged<bool>>{};
        final query = _search.trim().toLowerCase();
        bool matches(String value) => value.toLowerCase().contains(query);
        var section = '屏蔽开关';

        void toggle(
            String id, String label, bool value, ValueChanged<bool> change,
            {String? subtitle}) {
          rows.add({
            'id': id,
            'kind': 'toggle',
            'section': section,
            'label': label,
            'value': value,
            if (subtitle != null) 'subtitle': subtitle,
          });
          changes[id] = change;
        }

        void action(String id, String label, VoidCallback tap,
            {String? subtitle,
            String? symbol,
            bool enabled = true,
            bool destructive = false,
            List<Map<String, Object>> actions = const []}) {
          rows.add({
            'id': id,
            'section': section,
            'label': label,
            'enabled': enabled,
            if (subtitle != null) 'subtitle': subtitle,
            if (symbol != null) 'symbol': symbol,
            if (destructive) 'destructive': true,
            if (actions.isNotEmpty) 'actions': actions,
          });
          if (enabled) taps[id] = tap;
        }

        void empty(String id, String label) {
          rows.add({
            'id': id,
            'kind': 'info',
            'section': section,
            'label': query.isEmpty ? label : '没有匹配的结果',
          });
        }

        Map<String, Object> swipeAction(
            String id, String label, String symbol, VoidCallback tap,
            {bool destructive = false}) {
          taps[id] = tap;
          return {
            'id': id,
            'label': label,
            'symbol': symbol,
            if (destructive) 'destructive': true,
          };
        }

        toggle('shield', '启用弹幕屏蔽', settings.danmuShieldEnable.value,
            settings.setDanmuShieldEnable,
            subtitle: '关闭后，关键词和用户屏蔽都会暂时失效');
        toggle('keyword', '启用关键词屏蔽', settings.danmuKeywordShieldEnable.value,
            settings.setDanmuKeywordShieldEnable);
        toggle('user', '启用用户屏蔽', settings.danmuUserShieldEnable.value,
            settings.setDanmuUserShieldEnable);

        section = '关键词屏蔽';
        final keywords = settings.shieldList.where(matches).toList();
        action('addKeyword', '添加关键词', _addRule, symbol: 'plus');
        for (final keyword in keywords) {
          action(
            'keyword:$keyword',
            keyword,
            () => widget.page._showEditValueDialog(
              title: '编辑关键词',
              initialValue: keyword,
              hintText: '请输入关键词或正则表达式',
              emptyMessage: '请输入关键词',
              failureMessage: '更新关键词失败',
              onConfirm: (value) => controller.edit(keyword, value),
            ),
            actions: [
              swipeAction('deleteKeyword:$keyword', '删除', 'trash',
                  () => controller.remove(keyword),
                  destructive: true),
            ],
          );
        }
        if (keywords.isEmpty) empty('emptyKeywords', '当前还没有过滤关键词');
        action('clearKeywords', '清空关键词', controller.clearKeywords,
            enabled: settings.shieldList.isNotEmpty, destructive: true);

        section = '用户屏蔽';
        final site = controller.currentUserSiteId;
        final allUsers = controller.currentUserShieldValues;
        final users = allUsers.where(matches).toList();
        final total = settings
            .getUserShieldValues(siteId: site, includeGlobal: true)
            .length;
        action('userSite', '屏蔽平台', _pickUserSite,
            subtitle: controller.currentUserSiteLabel);
        action('addUser', '添加用户名', () => _addRule(siteId: site),
            symbol: 'person.badge.plus');
        if (site != controller.userShieldSiteIds.first) {
          rows.add({
            'id': 'userCount',
            'kind': 'info',
            'section': section,
            'label': '当前分组 ${allUsers.length} 人，含全平台设置共 $total 人',
          });
        }
        for (final user in users) {
          action(
            'user:$site:$user',
            user,
            () => widget.page._showEditValueDialog(
              title: '编辑用户名',
              initialValue: user,
              hintText: '请输入要屏蔽的用户名',
              emptyMessage: '请输入用户名',
              failureMessage: '更新用户名失败',
              onConfirm: (value) =>
                  controller.editUser(user, value, siteId: site),
            ),
            actions: [
              swipeAction('deleteUser:$site:$user', '删除', 'trash',
                  () => controller.removeUser(user, siteId: site),
                  destructive: true),
            ],
          );
        }
        if (users.isEmpty) empty('emptyUsers', '当前分组还没有屏蔽用户名');
        action('clearUsers', '清空当前分组', controller.clearUsers,
            enabled: allUsers.isNotEmpty, destructive: true);
        action('clearAllUsers', '清空全部平台',
            () => controller.clearUsers(clearAll: true),
            enabled: settings.userShieldList.isNotEmpty, destructive: true);

        section = '屏蔽预设';
        final presets =
            settings.shieldPresetList.where((item) => matches(item.name));
        action('savePreset', '保存当前', widget.page._showSavePresetDialog,
            symbol: 'bookmark.badge.plus');
        for (final preset in presets) {
          final name = preset.name;
          final total = preset.userGroups.values
              .fold(0, (sum, list) => sum + list.length);
          action(
            'preset:$name',
            name,
            () => widget.page._showSavePresetDialog(name),
            subtitle:
                '关键词 ${preset.keywords.length} 个，用户 $total 个，分组 ${preset.userGroups.length} 个',
            actions: [
              swipeAction('deletePreset:$name', '删除', 'trash',
                  () => widget.page._showDeletePresetDialog(name),
                  destructive: true),
              swipeAction('applyPreset:$name', '启用', 'checkmark',
                  () => controller.applyPreset(name)),
            ],
          );
        }
        if (presets.isEmpty) empty('emptyPresets', '还没有保存过屏蔽预设');
        action('backups', '管理备份', () => Get.toNamed(RoutePath.kSync),
            symbol: 'archivebox');

        return IosNativeList(
          bottomInset: MediaQuery.paddingOf(context).bottom,
          items: rows,
          searchHint: '搜索关键词、用户名或预设',
          searchText: _search,
          dark: Theme.of(context).brightness == Brightness.dark,
          fallback: widget.fallback,
          onEvent: (id, event, value) {
            if (!mounted || controller.isClosed) return;
            if (event == 'search' && value is String) {
              setState(() => _search = value);
            } else if (event == 'tap') {
              taps[id]?.call();
            } else if (event == 'change' && value is bool) {
              changes[id]?.call(value);
            }
          },
        );
      });
}
