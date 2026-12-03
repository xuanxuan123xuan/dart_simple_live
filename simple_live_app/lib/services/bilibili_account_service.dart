import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/account/bilibili_user_info_page.dart';
import 'package:simple_live_app/requests/http_client.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_core/simple_live_core.dart';

class BiliBiliAccountService extends GetxService {
  static const _ohosWebCookieChannel =
      MethodChannel('simple_live/ohos_web_cookie');
  static BiliBiliAccountService get instance =>
      Get.find<BiliBiliAccountService>();

  var logined = false.obs;

  var cookie = "";
  var uid = 0;
  var name = "未登录".obs;

  @override
  void onInit() {
    cookie = LocalStorageService.instance
        .getValue(LocalStorageService.kBilibiliCookie, "");
    logined.value = cookie.isNotEmpty;
    loadUserInfo();
    super.onInit();
  }

  Future loadUserInfo() async {
    if (cookie.isEmpty) {
      return;
    }
    final requestedCookie = cookie;
    try {
      final result = await _requestUserInfo(requestedCookie);
      if (cookie != requestedCookie || isClosed) return;
      if (result["code"] == 0) {
        var info = BiliBiliUserInfoModel.fromJson(result["data"]);
        name.value = info.uname ?? "未登录";
        uid = info.mid ?? 0;
        setSite();
      } else {
        SmartDialog.showToast("哔哩哔哩登录已失效，请重新登录");
        logout();
      }
    } catch (e) {
      SmartDialog.showToast("获取哔哩哔哩用户信息失败，可前往账号管理重试");
    }
  }

  Future<dynamic> _requestUserInfo(String candidate) =>
      HttpClient.instance.getJson(
        "https://api.bilibili.com/x/member/web/account",
        header: {"Cookie": candidate},
        sensitive: true,
      );

  Future<bool> importSyncCookie(String candidate) async {
    final previous = cookie;
    final BiliBiliUserInfoModel info;
    try {
      final result = await _requestUserInfo(candidate);
      if (result is! Map || result["code"] != 0 || cookie != previous || isClosed) {
        return false;
      }
      info = BiliBiliUserInfoModel.fromJson(result["data"]);
    } catch (_) {
      return false;
    }
    if ((info.mid ?? 0) <= 0) return false;
    await LocalStorageService.instance.setValue(
      LocalStorageService.kBilibiliCookie,
      candidate,
    );
    if (cookie != previous || isClosed) return false;
    cookie = candidate;
    logined.value = true;
    name.value = info.uname ?? "未登录";
    uid = info.mid ?? 0;
    setSite();
    return true;
  }

  void setSite() {
    var site = (Sites.allSites[Constant.kBiliBili]!.liveSite as BiliBiliSite);
    site.userId = uid;
    site.cookie = cookie;
  }

  void setCookie(String cookie) {
    this.cookie = cookie;
    LocalStorageService.instance
        .setValue(LocalStorageService.kBilibiliCookie, cookie);
    logined.value = cookie.isNotEmpty;
  }

  void logout() async {
    cookie = "";
    uid = 0;
    name.value = "未登录";
    setSite();
    LocalStorageService.instance
        .setValue(LocalStorageService.kBilibiliCookie, "");
    logined.value = false;

    if (Platform.isAndroid || Platform.isIOS) {
      CookieManager cookieManager = CookieManager.instance();
      await cookieManager.deleteAllCookies();
    } else if (Utils.isOhos) {
      await _ohosWebCookieChannel.invokeMethod<void>('clearCookies');
    }
  }
}
