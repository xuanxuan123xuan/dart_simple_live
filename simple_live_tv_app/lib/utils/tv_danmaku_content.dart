import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:flutter/material.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// 把平台下发的 [LiveMessage] 转成画布可直接绘制的弹幕内容。
///
/// 单直播间与多开房间共用这一条链路，保证图片表情、混排顺序和颜色一致：
/// * [LiveMessage.message] 与 [LiveMessage.color] 原样保留；
/// * [renderEmoji] 开启且存在有效 [LiveMessage.spans] 时，按原始顺序生成
///   文字/图片片段；
/// * [LiveMessage.spans] 为空时回退到 [LiveMessage.imageUrls]；
/// * [renderEmoji] 关闭时不传任何图片数据，保持设置语义。
DanmakuContentItem buildTvDanmakuContentItem(
  LiveMessage message, {
  required bool renderEmoji,
}) {
  final parts = renderEmoji ? buildTvDanmakuContentParts(message.spans) : null;
  return DanmakuContentItem(
    message.message,
    color: Color.fromARGB(
      255,
      message.color.r,
      message.color.g,
      message.color.b,
    ),
    imageUrls: renderEmoji && parts == null ? message.imageUrls : null,
    parts: parts,
  );
}

/// 按 [LiveMessageSpan] 的原始顺序生成文字/图片片段。
///
/// 返回 `null` 表示没有可用的富文本片段，调用方应回退到
/// [LiveMessage.imageUrls]。图片片段会带上 [LiveMessageSpan.fallbackText]，
/// 资源加载失败时画布至少还能显示原始表情文本；图片地址缺失时则直接退化成
/// 文字片段，避免表情被静默丢弃。
List<DanmakuContentPart>? buildTvDanmakuContentParts(
  List<LiveMessageSpan>? spans,
) {
  final source = spans ?? const <LiveMessageSpan>[];
  if (source.isEmpty) {
    return null;
  }

  final parts = <DanmakuContentPart>[];
  for (final span in source) {
    if (span.isText) {
      parts.add(DanmakuContentPart.text(span.text!));
      continue;
    }
    if (span.isImage) {
      parts.add(
        DanmakuContentPart.image(
          span.imageUrl!.trim(),
          fallbackText: span.fallbackText,
        ),
      );
      continue;
    }
    final fallback = (span.fallbackText ?? "").trim();
    if (fallback.isNotEmpty) {
      parts.add(DanmakuContentPart.text(fallback));
    }
  }
  return parts.isEmpty ? null : parts;
}
