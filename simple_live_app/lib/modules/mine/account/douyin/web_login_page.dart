import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/mine/account/douyin/web_login_controller.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';

class DouyinWebLoginPage extends GetView<DouyinWebLoginController> {
  const DouyinWebLoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PageBar(
        '抖音网页登录',
        actions: [
          BarAction('刷新', 'arrow.clockwise', controller.reload,
              icon: Icons.refresh),
          BarAction(
              '保存', 'square.and.arrow.down', () => controller.saveCookie(),
              icon: Icons.save_outlined, showLabel: true),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: Obx(() {
            final value = controller.progress.value;
            return value >= 1
                ? const SizedBox(height: 3)
                : LinearProgressIndicator(minHeight: 3, value: value);
          }),
        ),
      ),
      body: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: const ListTile(
              dense: true,
              leading: Icon(Icons.qr_code_scanner),
              title: Text('用抖音 App 扫码或验证码登录，登录成功后会自动保存，也可以点右上角保存。'),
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
                title: const Text('登录网页加载失败'),
                subtitle: Text(error),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: controller.fallbackToCookieLogin,
                      child: const Text('改用 Cookie 登录'),
                    ),
                    TextButton(
                      onPressed: controller.reload,
                      child: const Text('重试'),
                    ),
                  ],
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
                sharedCookiesEnabled: true,
                thirdPartyCookiesEnabled: true,
                javaScriptCanOpenWindowsAutomatically: true,
                supportMultipleWindows: true,
              ),
              onCreateWindow: (webController, action) async {
                final url = action.request.url;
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
    );
  }
}
