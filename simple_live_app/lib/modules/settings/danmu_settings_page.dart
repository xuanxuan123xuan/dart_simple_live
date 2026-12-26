import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';
import 'package:simple_live_app/widgets/staggered_children.dart';

part 'native_danmu_settings.dart';

class DanmuSettingsPage extends StatelessWidget {
  const DanmuSettingsPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const PageBar("弹幕设置"),
      body: const NativeDanmuSettingsView(),
    );
  }
}

class DanmuSettingsView extends GetView<AppSettingsController> {
  static const _fontWeightNames = <int, String>{
    1: '极细',
    2: '很细',
    3: '细',
    4: '正常',
    5: '小粗',
    6: '偏粗',
    7: '粗',
    8: '很粗',
    9: '极粗',
  };

  final Function()? onTapDanmuShield;
  final DanmakuController? danmakuController;
  final String? siteId;
  final double? previewViewportHeight;

  const DanmuSettingsView({
    this.onTapDanmuShield,
    this.danmakuController,
    this.siteId,
    this.previewViewportHeight,
    super.key,
  });

  double _resolvePreviewViewportHeight(BuildContext context) {
    if (previewViewportHeight != null && previewViewportHeight! > 0) {
      return previewViewportHeight!;
    }
    final size = MediaQuery.sizeOf(context);
    final shortest = size.width < size.height ? size.width : size.height;
    return (shortest * 9 / 16)
        .clamp(size.height < 180 ? size.height : 180.0, size.height);
  }

  Future<int?> _editDanmuLimit(
      BuildContext context, String title, int value) async {
    final native = await IosPanel.show(
      title: title,
      message: '0 表示不限',
      kind: 'form',
      items: [
        {
          'id': 'limit',
          'label': title,
          'kind': 'text',
          'value': '$value',
          'keyboard': 'number'
        },
      ],
      actions: [
        {'id': 'save', 'label': '确定'},
      ],
      validate: (values) {
        final limit =
            int.tryParse((values['limit'] as String? ?? '').trim(), radix: 10);
        return limit == null || limit < 0 ? '请输入非负整数' : null;
      },
    );
    if (native.handled) {
      return native.action == 'save'
          ? int.tryParse((native.values['limit'] as String? ?? '').trim(),
              radix: 10)
          : null;
    }
    if (!context.mounted) return null;
    final formKey = GlobalKey<FormState>();
    var input = value.toString();

    int? parseLimit() => int.tryParse(input.trim(), radix: 10);

    return showDialog<int>(
      context: context,
      builder: (dialogContext) {
        void save() {
          if (formKey.currentState!.validate()) {
            Navigator.of(dialogContext).pop(parseLimit());
          }
        }

        return AlertDialog(
          title: Text(title),
          scrollable: true,
          content: Form(
            key: formKey,
            child: TextFormField(
              initialValue: input,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(helperText: "0 表示不限"),
              onChanged: (text) => input = text,
              onFieldSubmitted: (_) => save(),
              validator: (_) {
                final limit = parseLimit();
                return limit == null || limit < 0 ? "请输入非负整数" : null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text("取消"),
            ),
            TextButton(onPressed: save, child: const Text("确定")),
          ],
        );
      },
    );
  }

  void _updatePreviewOption(double viewportHeight, DanmakuController? preview) {
    if (preview == null) return;
    final settings = controller;
    final hidden = settings.resolveDanmuTargetLineCount(
          viewportHeight: viewportHeight,
        ) <=
        0;
    if (hidden) preview.clear();
    preview.updateOption(
      preview.option.copyWith(
        area:
            settings.resolveDanmuEffectiveArea(viewportHeight: viewportHeight),
        lineHeight:
            settings.resolveDanmuLineHeight(viewportHeight: viewportHeight),
        fontSize: settings.danmuSize.value,
        fontWeight: settings.danmuFontWeight.value,
        duration: settings.danmuSpeed.value.toInt(),
        opacity: settings.danmuOpacity.value,
        hideTop: hidden,
        hideBottom: hidden,
        hideScroll: hidden,
        hideSpecial: hidden,
      ),
    );
  }

  void _clampLineCount(double viewportHeight) {
    final maxLines = controller.estimateDanmuMaxVisibleLineCount(
        viewportHeight: viewportHeight);
    if (controller.danmuLineCount.value > maxLines) {
      controller.setDanmuLineCount(maxLines);
    }
  }

  void _setDedupeWindow(int value) {
    controller.setDanmuDedupeWindow(value);
    if (controller.danmuDedupeStrictMode &&
        controller.danmuDedupeWindow.value >
            AppSettingsController.kDanmuDedupeStrictWarnWindow) {
      SmartDialog.showToast("过滤窗口超过 20 条后，弹幕可能会明显变少");
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveViewportHeight = _resolvePreviewViewportHeight(context);
    void updatePreviewOption() {
      _updatePreviewOption(effectiveViewportHeight, danmakuController);
    }

    return StaggeredChildren(
      children: [
        Padding(
          padding: AppStyle.edgeInsetsA12.copyWith(top: 0),
          child: Text(
            "弹幕屏蔽",
            style: Get.textTheme.titleSmall,
          ),
        ),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsSwitch(
                  title: "启用弹幕屏蔽",
                  subtitle: "关闭后，关键词和用户屏蔽都会暂时失效",
                  value: controller.danmuShieldEnable.value,
                  onChanged: controller.setDanmuShieldEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "启用关键词屏蔽",
                  value: controller.danmuKeywordShieldEnable.value,
                  onChanged: controller.setDanmuKeywordShieldEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "启用用户屏蔽",
                  subtitle: "也可以在直播间点击用户名，快速屏蔽或取消屏蔽",
                  value: controller.danmuUserShieldEnable.value,
                  onChanged: controller.setDanmuUserShieldEnable,
                ),
              ),
              AppStyle.divider,
              SettingsAction(
                title: "打开屏蔽管理",
                onTap: onTapDanmuShield ??
                    () => Get.toNamed(RoutePath.kSettingsDanmuShield),
              ),
            ],
          ),
        ),
        Padding(
          padding: AppStyle.edgeInsetsA12.copyWith(top: 24),
          child: Text(
            "弹幕显示",
            style: Get.textTheme.titleSmall,
          ),
        ),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsSwitch(
                  title: "默认开启",
                  value: controller.danmuEnable.value,
                  onChanged: controller.setDanmuEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "显示弹幕表情",
                  value: controller.danmuRenderEmoji.value,
                  onChanged: controller.setDanmuRenderEmoji,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "重点动态",
                  subtitle: "汇总短时间内重复较多的弹幕内容",
                  value: controller.liveEventFlowEnable.value,
                  onChanged: controller.setLiveEventFlowEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "全屏显示重点动态",
                  subtitle: "在播放器全屏时显示当前重复弹幕摘要",
                  value: controller.liveEventFlowOverlayEnable.value,
                  onChanged: controller.setLiveEventFlowOverlayEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "动态统计跨度",
                  subtitle: "多少秒内的重复弹幕合并计数",
                  value: controller.liveEventFlowWindowSeconds.value,
                  min: AppSettingsController.kLiveEventFlowMinWindowSeconds,
                  max: AppSettingsController.kLiveEventFlowMaxWindowSeconds,
                  step: 5,
                  onChanged: controller.setLiveEventFlowWindowSeconds,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "动态展示时间",
                  subtitle: "一条动态多久没有更新后自动消失",
                  value: controller.liveEventFlowDisplaySeconds.value,
                  min: AppSettingsController.kLiveEventFlowMinDisplaySeconds,
                  max: AppSettingsController.kLiveEventFlowMaxDisplaySeconds,
                  step: 1,
                  onChanged: controller.setLiveEventFlowDisplaySeconds,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "动态起显次数",
                  subtitle: "同一句重复达到多少次后进入重点动态",
                  value: controller.liveEventFlowMinCount.value,
                  min: AppSettingsController.kLiveEventFlowMinCount,
                  max: AppSettingsController.kLiveEventFlowMaxCount,
                  step: 1,
                  onChanged: controller.setLiveEventFlowMinCount,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "动态保留数量",
                  subtitle: "控制动态页最多保留多少条摘要",
                  value: controller.liveEventFlowLimit.value,
                  min: AppSettingsController.kLiveEventFlowMinLimit,
                  max: AppSettingsController.kLiveEventFlowMaxLimit,
                  step: 50,
                  onChanged: controller.setLiveEventFlowLimit,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "重复弹幕过滤",
                  subtitle: controller.danmuDedupeStrictMode
                      ? "刷屏严父：不同用户重复发同一句也只显示一次"
                      : "普通：同一用户在最近若干条内重复发同一句只显示一次",
                  value: controller.danmuDedupeEnable.value,
                  onChanged: controller.setDanmuDedupeEnable,
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsMenu<int>(
                  title: "过滤模式",
                  subtitle: "刷屏严父会忽略用户，只按弹幕内容去重",
                  value: controller.danmuDedupeMode.value,
                  valueMap: const {
                    AppSettingsController.kDanmuDedupeModeUser: "普通",
                    AppSettingsController.kDanmuDedupeModeStrict: "刷屏严父",
                  },
                  onChanged: controller.setDanmuDedupeMode,
                ),
              ),
              AppStyle.divider,
              Obx(() {
                final strictMode = controller.danmuDedupeStrictMode;
                return SettingsNumber(
                  title: "过滤窗口",
                  subtitle: strictMode
                      ? "严父默认 10 条；超过 20 条可能会让弹幕明显变少"
                      : "默认 10 条；窗口越大越容易过滤刷屏",
                  value: controller.danmuDedupeWindow.value,
                  min: controller.danmuDedupeWindowMin,
                  max: AppSettingsController.kDanmuDedupeMaxWindow,
                  onChanged: _setDedupeWindow,
                );
              }),
              Obx(() {
                if (controller.danmuDedupeStrictMode) {
                  return const SizedBox.shrink();
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppStyle.divider,
                    SettingsNumber(
                      title: "过滤步长",
                      subtitle: "默认 2；数值越大检查窗口移动越少",
                      value: controller.danmuDedupeStep.value,
                      min: 1,
                      max: 20,
                      onChanged: controller.setDanmuDedupeStep,
                    ),
                  ],
                );
              }),
              AppStyle.divider,
              Obx(
                () => SettingsMenu<int>(
                  title: "滚动弹幕密度",
                  subtitle: "弹幕密集时按比例抽样，弹幕较少时尽量保留",
                  value: controller.danmuDensity.value,
                  valueMap: {
                    for (final density
                        in AppSettingsController.danmuDensityOptions)
                      density: "$density%",
                  },
                  onChanged: controller.setDanmuDensity,
                ),
              ),
              AppStyle.divider,
              Obx(() {
                const title = "每秒弹幕上限";
                final value = controller.danmuMaxPerSecond.value;
                return SettingsAction(
                  title: title,
                  value: value == 0 ? "不限" : "$value 条/秒",
                  onTap: () async {
                    final limit = await _editDanmuLimit(context, title, value);
                    if (limit != null) {
                      await controller.setDanmuMaxPerSecond(limit);
                    }
                  },
                );
              }),
              AppStyle.divider,
              Obx(() {
                const title = "同屏弹幕上限";
                final value = controller.danmuMaxVisible.value;
                return SettingsAction(
                  title: title,
                  value: value == 0 ? "不限" : "$value 条",
                  onTap: () async {
                    final limit = await _editDanmuLimit(context, title, value);
                    if (limit != null) {
                      await controller.setDanmuMaxVisible(limit);
                    }
                  },
                );
              }),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "显示区域",
                  value: (controller.danmuArea.value * 100).round(),
                  min: 10,
                  max: 100,
                  step: 10,
                  unit: "%",
                  onChanged: (e) {
                    controller.setDanmuArea(e / 100);
                    _clampLineCount(effectiveViewportHeight);
                    updatePreviewOption();
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => Column(
                  children: [
                    SettingsMenu<int>(
                      title: "显示几行",
                      subtitle: "优先按这里显示，超过当前区域和字体能容纳的上限时自动收紧",
                      value: controller.resolveDanmuTargetLineCount(
                        viewportHeight: effectiveViewportHeight,
                      ),
                      valueMap: _buildDanmuLineValueMap(
                        controller.estimateDanmuMaxVisibleLineCount(
                          viewportHeight: effectiveViewportHeight,
                        ),
                      ),
                      onChanged: (e) {
                        controller.setDanmuLineCount(e);
                        updatePreviewOption();
                      },
                    ),
                    Padding(
                      padding: AppStyle.edgeInsetsH16.copyWith(
                        top: 4,
                        bottom: 12,
                      ),
                      child: _buildDanmuLineHint(
                        context,
                        effectiveViewportHeight,
                      ),
                    ),
                  ],
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "不透明度",
                  value: (controller.danmuOpacity.value * 100).round(),
                  min: 10,
                  max: 100,
                  step: 10,
                  unit: "%",
                  onChanged: (e) {
                    controller.setDanmuOpacity(e / 100.0);
                    updatePreviewOption();
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "字体大小",
                  value: controller.danmuSize.value.toInt(),
                  min: 8,
                  max: 72,
                  onChanged: (e) {
                    controller.setDanmuSize(e.toDouble());
                    _clampLineCount(effectiveViewportHeight);
                    updatePreviewOption();
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "字体粗细",
                  value: controller.danmuFontWeight.value,
                  min: 1,
                  max: 9,
                  step: 1,
                  valueFormatter: (value) =>
                      _fontWeightNames[value] ?? '$value',
                  onChanged: (e) {
                    controller.setDanmuFontWeight(e);
                    updatePreviewOption();
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "滚动速度",
                  subtitle: "弹幕持续时间（秒），越小速度越快",
                  value: controller.danmuSpeed.value.toInt(),
                  min: 4,
                  max: 20,
                  onChanged: (e) {
                    controller.setDanmuSpeed(e.toDouble());
                    updatePreviewOption();
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: siteId == null ? "全局弹幕延迟" : "全局延迟兜底",
                  subtitle: "单位毫秒，适合不同平台节奏不同或网络抖动时微调",
                  value: controller.danmuDelayMs.value,
                  min: 0,
                  max: 5000,
                  step: 100,
                  unit: "ms",
                  onChanged: (e) => controller.setDanmuDelayMs(e),
                ),
              ),
              if (siteId != null) ...[
                AppStyle.divider,
                Obx(
                  () => SettingsNumber(
                    title: "${controller.resolveShieldSiteLabel(siteId)} 平台补偿",
                    subtitle: "只对当前平台生效，会覆盖上面的全局延迟",
                    value: controller.getDanmuDelayMs(siteId),
                    min: 0,
                    max: 5000,
                    step: 100,
                    unit: "ms",
                    onChanged: (e) => controller.setDanmuDelayMs(
                      e,
                      siteId: siteId,
                    ),
                  ),
                ),
              ],
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "顶部安全边距",
                  subtitle: "异形屏或状态栏遮挡时可微调",
                  value: controller.danmuTopMargin.value.toInt(),
                  min: 0,
                  max: 48,
                  step: 4,
                  onChanged: (e) {
                    controller.setDanmuTopMargin(e.toDouble());
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "底部安全边距",
                  subtitle: "导航栏或手势条遮挡时可微调",
                  value: controller.danmuBottomMargin.value.toInt(),
                  min: 0,
                  max: 48,
                  step: 4,
                  onChanged: (e) {
                    controller.setDanmuBottomMargin(e.toDouble());
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Map<int, String> _buildDanmuLineValueMap(int maxLines) {
    return {
      0: "不显示弹幕",
      for (int i = 1; i <= maxLines; i++) i: "$i 行",
    };
  }

  Widget _buildDanmuLineHint(BuildContext context, double viewportHeight) {
    final maxLines = controller.estimateDanmuMaxVisibleLineCount(
      viewportHeight: viewportHeight,
    );
    final actualLines = controller.resolveDanmuActualLineCount(
      viewportHeight: viewportHeight,
    );
    if (actualLines <= 0) {
      return Text(
        "按当前区域和字体估算，最多大约能排满 $maxLines 行；你现在选择不显示弹幕。",
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Colors.grey,
            ),
      );
    }

    return Text(
      "按当前区域和字体估算，最多大约能排满 $maxLines 行；你现在会显示约 $actualLines 行。",
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Colors.grey,
          ),
    );
  }

  void updateDanmuOption(DanmakuOption? option) {
    if (danmakuController == null || option == null) return;
    danmakuController!.updateOption(option);
  }
}
