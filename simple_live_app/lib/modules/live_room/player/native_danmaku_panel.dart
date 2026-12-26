import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

/// Returns false for the full Flutter settings panel or unavailable bridge.
Future<bool> showNativeDanmakuPanel(LiveRoomController room) async {
  if (!IosPanel.available) return false;
  final settings = AppSettingsController.instance;
  final viewport = room.danmakuViewportHeight.value > 0
      ? room.danmakuViewportHeight.value
      : (Get.size.shortestSide * 9 / 16).clamp(180.0, Get.size.height);
  void updatePreview() {
    final preview = room.danmakuController;
    if (preview == null) return;
    final area = settings.danmuArea.value;
    final size = settings.danmuSize.value;
    final lines = settings.danmuLineCount.value;
    final hidden = settings.resolveDanmuTargetLineCount(
            viewportHeight: viewport,
            area: area,
            fontSize: size,
            lineCount: lines) <=
        0;
    if (hidden) preview.clear();
    room.updateDanmuOption(preview.option.copyWith(
      area: settings.resolveDanmuEffectiveArea(
          viewportHeight: viewport,
          area: area,
          fontSize: size,
          lineCount: lines),
      lineHeight: settings.resolveDanmuLineHeight(
          viewportHeight: viewport,
          area: area,
          fontSize: size,
          lineCount: lines),
      fontSize: size,
      fontWeight: settings.danmuFontWeight.value,
      duration: settings.danmuSpeed.value.toInt(),
      opacity: settings.danmuOpacity.value,
      hideTop: hidden,
      hideBottom: hidden,
      hideScroll: hidden,
      hideSpecial: hidden,
    ));
  }

  final result = await IosPanel.show(
    title: '弹幕设置',
    kind: room.useBottomSheetPlayerMenus ? 'sheet' : 'side',
    tag: room.useBottomSheetPlayerMenus ? 'playerSheet' : 'playerSide',
    width: 400,
    items: [
      {
        'id': 'shield',
        'label': '启用弹幕屏蔽',
        'kind': 'toggle',
        'value': settings.danmuShieldEnable.value
      },
      {
        'id': 'keyword',
        'label': '启用关键词屏蔽',
        'kind': 'toggle',
        'value': settings.danmuKeywordShieldEnable.value
      },
      {
        'id': 'user',
        'label': '启用用户屏蔽',
        'kind': 'toggle',
        'value': settings.danmuUserShieldEnable.value
      },
      {
        'id': 'emoji',
        'label': '显示弹幕表情',
        'kind': 'toggle',
        'value': settings.danmuRenderEmoji.value
      },
      {
        'id': 'area',
        'label': '显示区域',
        'kind': 'slider',
        'value': settings.danmuArea.value * 100,
        'min': 10,
        'max': 100,
        'step': 10
      },
      {
        'id': 'opacity',
        'label': '不透明度',
        'kind': 'slider',
        'value': settings.danmuOpacity.value * 100,
        'min': 10,
        'max': 100,
        'step': 10
      },
      {
        'id': 'size',
        'label': '字体大小',
        'kind': 'slider',
        'value': settings.danmuSize.value,
        'min': 8,
        'max': 72,
        'step': 1
      },
      {
        'id': 'weight',
        'label': '字体粗细',
        'kind': 'slider',
        'value': settings.danmuFontWeight.value.toDouble(),
        'min': 1,
        'max': 9,
        'step': 1
      },
      {
        'id': 'speed',
        'label': '弹幕速度',
        'kind': 'slider',
        'value': settings.danmuSpeed.value,
        'min': 4,
        'max': 20,
        'step': 1
      },
      {'id': 'advanced', 'label': '完整弹幕设置'},
    ],
    onChange: (id, value) {
      if (room.isClosed) return;
      if (value is bool) {
        switch (id) {
          case 'shield':
            settings.setDanmuShieldEnable(value);
          case 'keyword':
            settings.setDanmuKeywordShieldEnable(value);
          case 'user':
            settings.setDanmuUserShieldEnable(value);
          case 'emoji':
            settings.setDanmuRenderEmoji(value);
        }
      } else if (value is num) {
        final number = value.toDouble();
        switch (id) {
          case 'area':
            settings.setDanmuArea(number / 100);
          case 'opacity':
            settings.setDanmuOpacity(number / 100);
          case 'size':
            settings.setDanmuSize(number);
          case 'weight':
            settings.setDanmuFontWeight(number.round());
          case 'speed':
            settings.setDanmuSpeed(number);
          default:
            return;
        }
        if (id == 'area' || id == 'size') {
          final maxLines = settings.estimateDanmuMaxVisibleLineCount(
              viewportHeight: viewport);
          if (settings.danmuLineCount.value > maxLines) {
            settings.setDanmuLineCount(maxLines);
          }
        }
        updatePreview();
      }
    },
  );
  return result.handled && result.action != 'advanced';
}
