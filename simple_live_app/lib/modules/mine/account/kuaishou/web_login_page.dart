import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/mine/account/kuaishou/web_login_controller.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

class KuaishouWebLoginPage extends GetView<KuaishouWebLoginController> {
  const KuaishouWebLoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    // The WebView session must be cleaned before the route is allowed to pop.
    controller.loginRoute = ModalRoute.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && IosNativeTabs.unobstructed) controller.requestClose();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: PageBar(
          controller.isChallengeFlow
              ? "完成快手安全验证"
              : "快手${controller.targetSlotName}网页登录",
          actions: [
            BarAction('刷新', 'arrow.clockwise', controller.reload,
                icon: Icons.refresh),
            BarAction(controller.isChallengeFlow ? "完成验证" : "保存",
                'square.and.arrow.down', () => controller.saveCookie(),
                icon: Icons.save_outlined, showLabel: true),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: Obx(() {
              final progress = controller.progress.value;
              if (progress >= 1) {
                return const SizedBox(height: 3);
              }
              return LinearProgressIndicator(minHeight: 3, value: progress);
            }),
          ),
        ),
        body: Column(
          children: [
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.cookie_outlined),
                title: Text(controller.isChallengeFlow
                    ? "请在页面内完成滑块验证，完成后点击右上角“完成验证”。"
                    : "完成快手网页登录后会自动保存并返回；右上角保存可用于手动重试。"),
              ),
            ),
            Obx(() {
              final error = controller.errorMessage.value;
              if (error.isEmpty) {
                return const SizedBox.shrink();
              }
              return Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: const Text("快手网页加载失败"),
                  subtitle: Text("$error\n请重试；仍无法打开时返回并选择 Cookie 登录。"),
                  trailing: TextButton(
                    onPressed: controller.reload,
                    child: const Text("重试"),
                  ),
                ),
              );
            }),
            Expanded(
              child: InAppWebView(
                onWebViewCreated: controller.onWebViewCreated,
                onLoadStart: controller.onLoadStart,
                onLoadStop: controller.onLoadStop,
                onProgressChanged: controller.onProgressChanged,
                onReceivedError: controller.onReceivedError,
                onReceivedHttpError: controller.onReceivedHttpError,
                initialSettings: InAppWebViewSettings(
                  userAgent: controller.userAgent,
                  javaScriptEnabled: true,
                  domStorageEnabled: true,
                  databaseEnabled: true,
                  // iOS CookieManager only reads the default data store.
                  // Backup-session isolation is managed by the controller.
                  incognito: false,
                  sharedCookiesEnabled: !controller.requiresFreshSession,
                  thirdPartyCookiesEnabled: true,
                  javaScriptCanOpenWindowsAutomatically: true,
                  supportMultipleWindows: true,
                ),
                onCreateWindow: (webController, createWindowAction) async {
                  final url = createWindowAction.request.url;
                  if (url != null) {
                    await webController.loadUrl(
                      urlRequest: URLRequest(url: url),
                    );
                  }
                  return false;
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
