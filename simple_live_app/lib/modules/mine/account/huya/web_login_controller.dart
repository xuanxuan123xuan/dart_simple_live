import 'package:flutter/services.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:webview_flutter/webview_flutter.dart' as ohos_webview;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/services/huya_account_service.dart';

class HuyaWebLoginController extends BaseController {
  static const _loginUrl = "https://www.huya.com/";
  static const _userAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36 Edg/125.0.0.0";

  InAppWebViewController? webViewController;
  static const _ohosCookies = MethodChannel('simple_live/ohos_web_cookie');
  ohos_webview.WebViewController? ohosWebViewController;

  @override
  void onInit() {
    super.onInit();
    if (!Utils.isOhos) return;
    ohosWebViewController = ohos_webview.WebViewController()
      ..setJavaScriptMode(ohos_webview.JavaScriptMode.unrestricted)
      ..setUserAgent(_userAgent)
      ..setNavigationDelegate(ohos_webview.NavigationDelegate(
        onProgress: (value) => progress.value = value / 100,
        onPageStarted: (_) => errorMessage.value = '',
        onPageFinished: (_) async {
          progress.value = 1;
          await saveCookie(silent: true);
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) {
            errorMessage.value = error.description;
            progress.value = 1;
          }
        },
      ))
      ..loadRequest(Uri.parse(_loginUrl));
  }

  final progress = 0.0.obs;
  final checking = false.obs;
  final errorMessage = "".obs;

  void onWebViewCreated(InAppWebViewController controller) {
    webViewController = controller;
    controller.loadUrl(
      urlRequest: URLRequest(url: WebUri(_loginUrl)),
    );
  }

  void onProgressChanged(InAppWebViewController controller, int value) {
    progress.value = value / 100;
  }

  void onLoadStart(InAppWebViewController controller, Uri? uri) {
    progress.value = 0;
    errorMessage.value = "";
  }

  void onLoadStop(InAppWebViewController controller, Uri? uri) async {
    progress.value = 1;
    await saveCookie(silent: true);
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

  void onReceivedHttpError(
    InAppWebViewController controller,
    WebResourceRequest request,
    WebResourceResponse response,
  ) {
    if (request.isForMainFrame == true) {
      progress.value = 1;
      errorMessage.value = "HTTP ${response.statusCode ?? "-"}";
    }
  }

  Future<void> reload() async {
    errorMessage.value = "";
    await ohosWebViewController?.reload();
    await webViewController?.reload();
  }

  Future<void> saveCookie({bool silent = false}) async {
    if (checking.value) {
      return;
    }
    checking.value = true;
    try {
      final cookie = await _readCookie();
      if (isClosed) return;
      if (cookie.isEmpty) {
        if (!silent) {
          SmartDialog.showToast("未读取到虎牙 Cookie");
        }
        return;
      }
      if (!_hasLoginState(cookie)) {
        if (!silent) {
          SmartDialog.showToast("还没有检测到登录态，请先在页面中完成虎牙登录");
        }
        return;
      }
      HuyaAccountService.instance.setCookie(cookie);
      SmartDialog.showToast("虎牙登录态已保存，可用画质以直播间为准");
      Get.back();
    } catch (e) {
      Log.w("保存虎牙 Cookie 失败：${e.runtimeType}");
      if (!silent) {
        SmartDialog.showToast("保存失败，请重试");
      }
    } finally {
      checking.value = false;
    }
  }

  Future<String> _readCookie() async {
    final values = <String, String>{};
    for (final url in const [
      "https://www.huya.com",
      "https://huya.com",
      "https://du.huya.com",
    ]) {
      if (Utils.isOhos) {
        final raw = await _ohosCookies
                .invokeMethod<String>('getCookie', {'url': url}) ??
            '';
        for (final part in raw.split(';')) {
          final index = part.indexOf('=');
          if (index < 1) continue;
          final name = part.substring(0, index).trim();
          final value = part.substring(index + 1).trim();
          if (name.isNotEmpty && value.isNotEmpty) {
            values.putIfAbsent(name, () => value);
          }
        }
        continue;
      }
      final cookies =
          await CookieManager.instance().getCookies(url: WebUri(url));
      for (final item in cookies) {
        final name = item.name.trim();
        final value = item.value.trim();
        if (name.isNotEmpty && value.isNotEmpty) {
          values.putIfAbsent(name, () => value);
        }
      }
    }
    return values.entries.map((e) => "${e.key}=${e.value}").join("; ");
  }

  bool _hasLoginState(String cookie) {
    final lower = cookie.toLowerCase();
    return lower.contains("udb_biztoken=") ||
        lower.contains("yyuid=") ||
        lower.contains("udb_cred=");
  }

  String get userAgent => _userAgent;
}
