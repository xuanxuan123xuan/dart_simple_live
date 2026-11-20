import 'dart:io';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';

/// TV 弹幕画布。
///
/// 单直播间与多开房间共用同一个视图和同一套参数，避免两边在字号、行高、
/// 表情缩放、显示区域和透明度上出现差异。
class TvDanmakuView extends StatelessWidget {
  const TvDanmakuView({
    super.key,
    required this.createdController,
    required this.option,
  });

  /// `DanmakuScreen` 创建后回传的渲染控制器。
  final void Function(DanmakuController controller) createdController;

  final DanmakuOption option;

  /// 轨道行高倍数。
  static const double lineHeight = 1.25;

  /// 表情相对字号的比例。
  static const double emojiScale = 1.4;

  /// 按当前设置构造弹幕参数，保持原有字号/区域/缩放/透明度不变。
  static DanmakuOption buildOption({
    required double fontSize,
    required double area,
    required int duration,
    required double opacity,
    String? fontFamily,
  }) {
    return DanmakuOption(
      fontSize: fontSize,
      fontFamily: fontFamily,
      area: area,
      lineHeight: lineHeight,
      emojiScale: emojiScale,
      duration: duration,
      opacity: opacity,
    );
  }

  /// Windows 上固定使用微软雅黑，避免默认字体缺字。
  static String? platformFontFamily() {
    return Platform.isWindows ? "Microsoft YaHei" : null;
  }

  @override
  Widget build(BuildContext context) {
    return DanmakuScreen(
      createdController: createdController,
      option: option,
    );
  }
}
