import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/routes/route_path.dart';

class XiaohongshuLinkOnlyNotice extends StatelessWidget {
  static String searchTitle({
    required bool anchors,
    required bool available,
  }) {
    if (available) return anchors ? '未找到相关主播' : '未找到相关直播间';
    return anchors ? '小红书主播搜索暂不可用' : '小红书直播搜索暂不可用';
  }

  const XiaohongshuLinkOnlyNotice({
    super.key,
    this.title = '暂无小红书直播推荐',
    this.errorMessage,
    this.onRetry,
  });

  final String title;
  final String? errorMessage;
  final VoidCallback? onRetry;

  static void _openLinkSearch() {
    Get.toNamed(RoutePath.kSearch, arguments: const {'pasteLiveLink': true});
  }

  @override
  Widget build(BuildContext context) {
    final message = errorMessage?.trim();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.link, size: 36),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center),
          if (message != null && message.isNotEmpty)
            Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              if (onRetry != null)
                TextButton(onPressed: onRetry, child: const Text('重试')),
              const TextButton(
                onPressed: _openLinkSearch,
                child: Text('粘贴直播链接'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
