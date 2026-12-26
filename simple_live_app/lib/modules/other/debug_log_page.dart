import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

class DebugLogPage extends StatelessWidget {
  const DebugLogPage({super.key});

  Future<void> _share(BuildContext context) async {
    final msg = Log.debugLogs
        .map((x) => "${x.datetime}\r\n${x.content}")
        .join('\r\n\r\n');
    // 接收方无法直接访问应用沙盒中的日志文件。
    final dir = await getTemporaryDirectory();
    final logFile =
        File('${dir.path}/${DateTime.now().millisecondsSinceEpoch}.log');
    await logFile.writeAsString(msg);

    // iPad 分享面板需要按钮的锚点矩形。
    if (!context.mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await Share.shareXFiles(
      [XFile(logFile.path)],
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AdaptiveBar(
        native: Builder(
            builder: (anchor) => Obx(() => NativeTopBar(
                  title: '当前运行日志',
                  actions: [
                    BarAction('分享当前运行日志', 'square.and.arrow.up',
                        Log.debugLogs.isEmpty ? null : () => _share(anchor)),
                    BarAction('清空当前列表', 'trash',
                        Log.debugLogs.isEmpty ? null : Log.debugLogs.clear),
                  ],
                ))),
        fallback: AppBar(
          title: const Text("当前运行日志"),
          actions: [
            Builder(
              builder: (buttonContext) => Obx(() => IconButton(
                    tooltip: "分享当前运行日志",
                    onPressed: Log.debugLogs.isEmpty
                        ? null
                        : () => _share(buttonContext),
                    icon: const Icon(Icons.share_outlined),
                  )),
            ),
            Obx(() => IconButton(
                  tooltip: "清空当前列表",
                  onPressed: Log.debugLogs.isEmpty ? null : Log.debugLogs.clear,
                  icon: const Icon(Icons.clear_all),
                )),
          ],
        ),
      ),
      body: Obx(() {
        final logs = Log.debugLogs.toList(growable: false);
        if (logs.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(Log.captureEnabled ? "暂无运行日志，复现问题后再来查看" : "尚未开启日志记录"),
                if (!Log.captureEnabled)
                  TextButton(
                    onPressed: () => Get.toNamed(RoutePath.kSupportTools),
                    child: const Text("前往日志记录与导出"),
                  ),
              ],
            ),
          );
        }
        return ListView.separated(
          itemCount: logs.length,
          separatorBuilder: (_, i) => const Divider(),
          padding: AppStyle.edgeInsetsA12,
          itemBuilder: (_, i) {
            final item = logs[i];
            return SelectableText(
              "${item.datetime}\r\n${item.content}",
              style: TextStyle(color: item.color, fontSize: 12),
            );
          },
        );
      }),
    );
  }
}
