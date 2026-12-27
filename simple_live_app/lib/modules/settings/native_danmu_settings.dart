part of 'danmu_settings_page.dart';

class NativeDanmuSettingsView extends StatelessWidget {
  const NativeDanmuSettingsView({
    super.key,
    this.view = const DanmuSettingsView(),
    this.inPanel = false,
    this.livePreview,
    this.isActive,
  });

  final DanmuSettingsView view;
  final bool inPanel;
  final DanmakuController? Function()? livePreview;
  final bool Function()? isActive;

  @override
  Widget build(BuildContext context) {
    void openShield() {
      if (inPanel) Navigator.of(context).pop();
      final onTap = view.onTapDanmuShield;
      if (onTap != null) {
        onTap();
      } else {
        Get.toNamed(RoutePath.kSettingsDanmuShield);
      }
    }

    final fallback = ListView(
      padding: inPanel ? AppStyle.edgeInsetsA12 : AppStyle.pagePadding(),
      children: [
        if (inPanel)
          DanmuSettingsView(
            danmakuController: livePreview?.call() ?? view.danmakuController,
            siteId: view.siteId,
            previewViewportHeight: view.previewViewportHeight,
            onTapDanmuShield: openShield,
          )
        else
          view,
      ],
    );
    if (IosNativeList.preferFlutter) return fallback;
    final settings = view.controller;
    final viewport = view._resolvePreviewViewportHeight(context);

    void updatePreview({bool clampLines = false}) {
      if (clampLines) view._clampLineCount(viewport);
      view._updatePreviewOption(
          viewport, livePreview?.call() ?? view.danmakuController);
    }

    return Obx(() {
      final rows = <Map<String, Object>>[];
      final onChange = <String, void Function(Object?)>{};
      final onTap = <String, VoidCallback>{};
      var section = '弹幕屏蔽';

      void toggle(
          String id, String label, bool value, ValueChanged<bool> change,
          {String? subtitle}) {
        rows.add({
          'id': id,
          'kind': 'toggle',
          'label': label,
          'section': section,
          'value': value,
          if (subtitle != null) 'subtitle': subtitle,
        });
        onChange[id] = (value) {
          if (value is bool) change(value);
        };
      }

      void slider(
        String id,
        String label,
        int value,
        int min,
        int max,
        ValueChanged<int> change, {
        int step = 1,
        String? subtitle,
        String Function(int)? formatValue,
      }) {
        rows.add({
          'id': id,
          'kind': 'slider',
          'label': label,
          'section': section,
          'value': value,
          'min': min,
          'max': max,
          'step': step,
          if (subtitle != null) 'subtitle': subtitle,
          if (formatValue != null) ...{
            'displayValue': formatValue(value),
            'labels': [
              for (var v = min; v <= max; v += step) formatValue(v),
            ],
          },
        });
        onChange[id] = (value) {
          if (value is num) change(value.round().clamp(min, max));
        };
      }

      void segments(String id, String label, int value,
          Map<int, String> choices, ValueChanged<int> change,
          {String? subtitle}) {
        final keys = choices.keys.toList();
        rows.add({
          'id': id,
          'kind': 'segments',
          'label': label,
          'section': section,
          'value': keys.indexOf(value),
          'labels': choices.values.toList(),
          if (subtitle != null) 'subtitle': subtitle,
        });
        onChange[id] = (value) {
          if (value is int && value >= 0 && value < keys.length) {
            change(keys[value]);
          }
        };
      }

      void action(String id, String label, VoidCallback tap,
          {String? subtitle}) {
        rows.add({
          'id': id,
          'label': label,
          'section': section,
          if (subtitle != null) 'subtitle': subtitle,
        });
        onTap[id] = tap;
      }

      void limit(String id, String title, int value, String unit,
          Future<void> Function(int) setLimit) {
        action(id, title, () async {
          final next = await view._editDanmuLimit(context, title, value);
          if (next != null && context.mounted && isActive?.call() != false) {
            await setLimit(next);
          }
        }, subtitle: value == 0 ? '不限' : '$value $unit');
      }

      toggle('shield', '启用弹幕屏蔽', settings.danmuShieldEnable.value,
          settings.setDanmuShieldEnable,
          subtitle: '关闭后，关键词和用户屏蔽都会暂时失效');
      toggle('keyword', '启用关键词屏蔽', settings.danmuKeywordShieldEnable.value,
          settings.setDanmuKeywordShieldEnable);
      toggle('user', '启用用户屏蔽', settings.danmuUserShieldEnable.value,
          settings.setDanmuUserShieldEnable);
      action('shieldSettings', '打开屏蔽管理', openShield);

      section = '弹幕显示';
      toggle('enabled', '默认开启', settings.danmuEnable.value,
          settings.setDanmuEnable);
      toggle('emoji', '显示弹幕表情', settings.danmuRenderEmoji.value,
          settings.setDanmuRenderEmoji);
      slider('area', '显示区域', (settings.danmuArea.value * 100).round(), 10, 100,
          (value) {
        settings.setDanmuArea(value / 100);
        updatePreview(clampLines: true);
      }, step: 10, formatValue: (value) => '$value%');
      final maxLines =
          settings.estimateDanmuMaxVisibleLineCount(viewportHeight: viewport);
      final actualLines =
          settings.resolveDanmuActualLineCount(viewportHeight: viewport);
      slider(
          'lines',
          '显示几行',
          settings.resolveDanmuTargetLineCount(viewportHeight: viewport),
          0,
          maxLines, (value) {
        settings.setDanmuLineCount(value);
        updatePreview();
      },
          formatValue: (value) => value == 0 ? '不显示弹幕' : '$value 行',
          subtitle: actualLines == 0
              ? '当前显示区域和字体最多可容纳约 $maxLines 行'
              : '当前约显示 $actualLines 行，最多可容纳约 $maxLines 行');
      slider('opacity', '不透明度', (settings.danmuOpacity.value * 100).round(), 10,
          100, (value) {
        settings.setDanmuOpacity(value / 100);
        updatePreview();
      }, step: 10, formatValue: (value) => '$value%');
      slider('size', '字体大小', settings.danmuSize.value.toInt(), 8, 72, (value) {
        settings.setDanmuSize(value.toDouble());
        updatePreview(clampLines: true);
      });
      slider('weight', '字体粗细', settings.danmuFontWeight.value, 1, 9, (value) {
        settings.setDanmuFontWeight(value);
        updatePreview();
      },
          formatValue: (value) =>
              DanmuSettingsView._fontWeightNames[value] ?? '$value');
      slider('speed', '滚动速度', settings.danmuSpeed.value.toInt(), 4, 20,
          (value) {
        settings.setDanmuSpeed(value.toDouble());
        updatePreview();
      }, subtitle: '弹幕持续时间，越短速度越快', formatValue: (value) => '$value 秒');
      segments(
        'density',
        '滚动弹幕密度',
        settings.danmuDensity.value,
        {
          for (final option in AppSettingsController.danmuDensityOptions)
            option: '$option%',
        },
        settings.setDanmuDensity,
        subtitle: '弹幕密集时按比例抽样，弹幕较少时尽量保留',
      );
      limit('perSecond', '每秒弹幕上限', settings.danmuMaxPerSecond.value, '条/秒',
          settings.setDanmuMaxPerSecond);
      limit('visible', '同屏弹幕上限', settings.danmuMaxVisible.value, '条',
          settings.setDanmuMaxVisible);

      section = '重复弹幕过滤';
      final strict = settings.danmuDedupeStrictMode;
      toggle('dedupe', '重复弹幕过滤', settings.danmuDedupeEnable.value,
          settings.setDanmuDedupeEnable,
          subtitle: strict ? '不同用户重复发同一句也只显示一次' : '同一用户重复发同一句只显示一次');
      segments(
          'dedupeMode',
          '过滤模式',
          settings.danmuDedupeMode.value,
          const {
            AppSettingsController.kDanmuDedupeModeUser: '普通',
            AppSettingsController.kDanmuDedupeModeStrict: '刷屏严父',
          },
          settings.setDanmuDedupeMode);
      slider(
        'dedupeWindow',
        '过滤窗口',
        settings.danmuDedupeWindow.value,
        settings.danmuDedupeWindowMin,
        AppSettingsController.kDanmuDedupeMaxWindow,
        view._setDedupeWindow,
        subtitle: strict ? '超过 20 条可能会让弹幕明显变少' : '窗口越大越容易过滤刷屏',
      );
      if (!strict) {
        slider('dedupeStep', '过滤步长', settings.danmuDedupeStep.value, 1, 20,
            settings.setDanmuDedupeStep,
            subtitle: '数值越大，检查窗口移动越少');
      }

      section = '重点动态';
      toggle('eventFlow', '重点动态', settings.liveEventFlowEnable.value,
          settings.setLiveEventFlowEnable,
          subtitle: '汇总短时间内重复较多的弹幕内容');
      toggle(
          'eventOverlay',
          '全屏显示重点动态',
          settings.liveEventFlowOverlayEnable.value,
          settings.setLiveEventFlowOverlayEnable);
      slider(
          'eventWindow',
          '动态统计跨度',
          settings.liveEventFlowWindowSeconds.value,
          AppSettingsController.kLiveEventFlowMinWindowSeconds,
          AppSettingsController.kLiveEventFlowMaxWindowSeconds,
          settings.setLiveEventFlowWindowSeconds,
          step: 5,
          formatValue: (value) => '$value 秒');
      slider(
          'eventTime',
          '动态展示时间',
          settings.liveEventFlowDisplaySeconds.value,
          AppSettingsController.kLiveEventFlowMinDisplaySeconds,
          AppSettingsController.kLiveEventFlowMaxDisplaySeconds,
          settings.setLiveEventFlowDisplaySeconds,
          formatValue: (value) => '$value 秒');
      slider(
          'eventCount',
          '动态起显次数',
          settings.liveEventFlowMinCount.value,
          AppSettingsController.kLiveEventFlowMinCount,
          AppSettingsController.kLiveEventFlowMaxCount,
          settings.setLiveEventFlowMinCount);
      slider(
          'eventLimit',
          '动态保留数量',
          settings.liveEventFlowLimit.value,
          AppSettingsController.kLiveEventFlowMinLimit,
          AppSettingsController.kLiveEventFlowMaxLimit,
          settings.setLiveEventFlowLimit,
          step: 50);

      section = '延迟和安全边距';
      final siteId = view.siteId;
      slider('delay', siteId == null ? '全局弹幕延迟' : '全局延迟兜底',
          settings.danmuDelayMs.value, 0, 5000, settings.setDanmuDelayMs,
          step: 100, formatValue: (value) => '$value ms');
      if (siteId != null) {
        slider(
          'siteDelay',
          '${settings.resolveShieldSiteLabel(siteId)} 平台补偿',
          settings.getDanmuDelayMs(siteId),
          0,
          5000,
          (value) => settings.setDanmuDelayMs(value, siteId: siteId),
          step: 100,
          subtitle: '仅对当前平台生效，会覆盖全局延迟',
          formatValue: (value) => '$value ms',
        );
      }
      slider('topMargin', '顶部安全边距', settings.danmuTopMargin.value.toInt(), 0,
          48, (value) => settings.setDanmuTopMargin(value.toDouble()),
          step: 4);
      slider('bottomMargin', '底部安全边距', settings.danmuBottomMargin.value.toInt(),
          0, 48, (value) => settings.setDanmuBottomMargin(value.toDouble()),
          step: 4);

      return IosNativeList(
        bottomInset: inPanel ? 0 : MediaQuery.paddingOf(context).bottom,
        title: inPanel ? '弹幕设置' : null,
        dark: Theme.of(context).brightness == Brightness.dark,
        items: rows,
        actions: [
          if (inPanel) {'id': 'done', 'label': '完成'}
        ],
        onEvent: (id, event, value) {
          if (!context.mounted || isActive?.call() == false) return;
          if (event == 'change') onChange[id]?.call(value);
          if (event == 'tap') {
            if (id == 'done') {
              Navigator.of(context).pop();
            } else {
              onTap[id]?.call();
            }
          }
        },
        fallback: inPanel
            ? Material(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('弹幕设置'),
                      trailing: TextButton(
                        onPressed: Navigator.of(context).pop,
                        child: const Text('完成'),
                      ),
                    ),
                    Expanded(child: fallback),
                  ],
                ),
              )
            : fallback,
      );
    });
  }
}
