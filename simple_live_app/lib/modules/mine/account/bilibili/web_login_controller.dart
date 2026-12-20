import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';

class BiliBiliWebLoginController extends BaseController {
  static const _loginUrl = 'https://passport.bilibili.com/login';

  InAppWebViewController? webViewController;
  final CookieManager cookieManager = CookieManager.instance();
  final progress = 0.0.obs;
  final checking = false.obs;
  final errorMessage = ''.obs;
  Timer? _sessionPollTimer;
  bool _pageReady = false;

  @override
  void onInit() {
    super.onInit();
    _sessionPollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) {
        if (_pageReady) {
          unawaited(logined(silent: true));
        }
      },
    );
  }

  @override
  void onClose() {
    _sessionPollTimer?.cancel();
    super.onClose();
  }

  void onWebViewCreated(InAppWebViewController controller) {
    webViewController = controller;
    controller.loadUrl(urlRequest: URLRequest(url: WebUri(_loginUrl)));
  }

  void onLoadStart(InAppWebViewController controller, Uri? uri) {
    _pageReady = false;
    progress.value = 0;
    errorMessage.value = '';
  }

  void onLoadStop(InAppWebViewController controller, Uri? uri) {
    _pageReady = true;
    progress.value = 1;
    unawaited(logined(silent: true));
  }

  void onProgressChanged(InAppWebViewController controller, int value) {
    progress.value = value / 100;
  }

  void onReceivedError(
    InAppWebViewController controller,
    WebResourceRequest request,
    WebResourceError error,
  ) {
    if (request.isForMainFrame == true) {
      progress.value = 1;
      errorMessage.value = error.description;
    }
  }

  Future<void> reload() async {
    errorMessage.value = '';
    await webViewController?.reload();
  }

  void toQRLogin() async {
    await Get.toNamed(RoutePath.kBiliBiliQRLogin);
    if (Get.currentRoute == RoutePath.kBiliBiliWebLogin) {
      Get.back();
    }
  }

  Future<bool> logined({bool silent = false}) async {
    if (checking.value) {
      return false;
    }
    checking.value = true;
    try {
      final cookieStr = await _readCookie();
      if (cookieStr.isEmpty || !hasBilibiliAuthenticatedSession(cookieStr)) {
        if (!silent) {
          SmartDialog.showToast('尚未检测到哔哩哔哩登录状态');
        }
        return false;
      }
      Log.i('已读取哔哩哔哩登录 Cookie');
      BiliBiliAccountService.instance.setCookie(cookieStr);
      await BiliBiliAccountService.instance.loadUserInfo();
      if (!BiliBiliAccountService.instance.logined.value) {
        return false;
      }
      SmartDialog.showToast('哔哩哔哩账号登录成功');
      Get.back();
      return true;
    } catch (e, stackTrace) {
      Log.e('读取哔哩哔哩登录状态失败：$e', stackTrace);
      if (!silent) {
        SmartDialog.showToast('保存登录状态失败：$e');
      }
      return false;
    } finally {
      checking.value = false;
    }
  }

  Future<String> _readCookie() async {
    final values = <String, String>{};
    for (final url in const [
      'https://bilibili.com',
      'https://www.bilibili.com',
      'https://passport.bilibili.com',
    ]) {
      final cookies = await cookieManager.getCookies(url: WebUri(url));
      for (final cookie in cookies) {
        if (cookie.name.isNotEmpty && cookie.value.isNotEmpty) {
          values[cookie.name] = cookie.value;
        }
      }
    }
    return values.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }
}

bool hasBilibiliAuthenticatedSession(String cookie) {
  return cookie.split(';').any((part) {
    final item = part.trim();
    return item.startsWith('SESSDATA=') && item.length > 'SESSDATA='.length;
  });
}
