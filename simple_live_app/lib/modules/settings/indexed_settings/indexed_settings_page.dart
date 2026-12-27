import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class IndexedSettingsPage extends GetView<IndexedSettingsController> {
  const IndexedSettingsPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const PageBar("主页设置"),
      body: ListView(
        padding: AppStyle.pagePadding(),
        children: [
          if (defaultTargetPlatform == TargetPlatform.iOS)
            const _NativeTabsSetting(),
          Padding(
            padding: AppStyle.edgeInsetsA12.copyWith(top: 0),
            child: Text(
              "主页排序 (长按拖动排序，重启后生效)",
              style: Get.textTheme.titleSmall,
            ),
          ),
          SettingsCard(
            child: Obx(
              () => ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                onReorderItem: controller.updateHomeSort,
                children: controller.homeSort.map(
                  (key) {
                    var e = Constant.allHomePages[key]!;
                    return ListTile(
                      key: ValueKey(e.title),
                      title: Text(e.title),
                      visualDensity: VisualDensity.compact,
                      leading: Icon(e.iconData),
                      trailing: const Icon(Icons.drag_handle),
                    );
                  },
                ).toList(),
              ),
            ),
          ),
          Padding(
            padding: AppStyle.edgeInsetsA12.copyWith(top: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("平台显示与排序", style: Get.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  "显示和排序立即生效；长按平台行或拖动手柄排序",
                  style: Get.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          SettingsCard(
            child: Obx(
              () => ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: controller.updateSiteSort,
                children: controller.siteSort.asMap().entries.map(
                  (entry) {
                    final index = entry.key;
                    final key = entry.value;
                    var e = Sites.allSites[key]!;
                    final visible = controller.isSiteVisible(e.id);
                    final isLastVisible =
                        visible && controller.visibleSiteCount <= 1;
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey(e.id),
                      index: index,
                      child: ListTile(
                        visualDensity: VisualDensity.compact,
                        title: Text(e.name),
                        subtitle:
                            isLastVisible ? const Text("至少保留一个平台显示") : null,
                        leading: Image.asset(
                          e.logo,
                          width: 24,
                          height: 24,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IosGlassSwitch(
                              semanticLabel: '${e.name}显示',
                              value: visible,
                              onChanged: isLastVisible
                                  ? null
                                  : (value) =>
                                      controller.setSiteVisible(e.id, value),
                              fallback: Switch(
                                key: ValueKey("platform-visibility-${e.id}"),
                                value: visible,
                                onChanged: isLastVisible
                                    ? null
                                    : (value) =>
                                        controller.setSiteVisible(e.id, value),
                              ),
                            ),
                            ReorderableDragStartListener(
                              index: index,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8),
                                child: Icon(Icons.drag_handle),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NativeTabsSetting extends StatefulWidget {
  const _NativeTabsSetting();

  @override
  State<_NativeTabsSetting> createState() => _NativeTabsSettingState();
}

class _NativeTabsSettingState extends State<_NativeTabsSetting> {
  late final _supported = IosNativeTabs.isSupported();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _supported,
      builder: (_, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: SettingsCard(
            child: Obx(
              () => SettingsSwitch(
                title: "iOS 原生液态玻璃（实验性）",
                subtitle:
                    "仅用于顶部导航栏、底部标签栏和栏内搜索、菜单。列表、表单和播放器操作保留应用原有样式。不可用时自动使用 Flutter 导航。",
                value: AppSettingsController.instance.iosNativeTabs.value,
                onChanged: AppSettingsController.instance.setIosNativeTabs,
              ),
            ),
          ),
        );
      },
    );
  }
}
