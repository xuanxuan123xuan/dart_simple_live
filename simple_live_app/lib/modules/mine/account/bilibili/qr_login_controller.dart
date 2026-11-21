import 'dart:async';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_client.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';

enum QRStatus {
  loading,
  unscanned,
  scanned,
  expired,
  failed,
}

class BiliBiliQRLoginController extends GetxController {
  @override
  void onInit() {
    loadQRCode();
    super.onInit();
  }

  final _login = BilibiliQrLoginClient();
  Timer? timer;

  var qrcodeUrl = "".obs;
  var qrcodeKey = "";

  /// 二维码状态
  /// - [0] 加载中
  /// - [1] 未扫描
  /// - [2] 已扫描，待确认
  /// - [3] 二维码已经失效
  /// - [4] 登录失败
  Rx<QRStatus> qrStatus = QRStatus.loading.obs;

  void loadQRCode() async {
    try {
      qrStatus.value = QRStatus.loading;

      final challenge = await _login.generate();
      qrcodeKey = challenge.key;
      qrcodeUrl.value = challenge.url;
      qrStatus.value = QRStatus.unscanned;
      startPoll();
    } catch (_) {
      SmartDialog.showToast("二维码加载失败");
      qrStatus.value = QRStatus.failed;
    }
  }

  void startPoll() {
    timer = Timer.periodic(
      const Duration(seconds: 3),
      (timer) {
        pollQRStatus();
      },
    );
  }

  void pollQRStatus() async {
    try {
      final result = await _login.poll(qrcodeKey);
      final code = result.code;
      final cookie = result.cookie;
      if (cookie != null) {
        timer?.cancel();
        final account = BiliBiliAccountService.instance;
        account.setCookie(cookie);
        await account.loadUserInfo();
        if (account.logined.value) {
          Get.back();
        } else {
          qrStatus.value = QRStatus.failed;
        }
      } else if (code == 86038) {
        qrStatus.value = QRStatus.expired;
        qrcodeKey = "";
        timer?.cancel();
      } else if (code == 86090) {
        qrStatus.value = QRStatus.scanned;
      }
    } on FormatException {
      timer?.cancel();
      qrStatus.value = QRStatus.failed;
      SmartDialog.showToast("哔哩哔哩扫码授权失败，请重试");
    } catch (_) {
      SmartDialog.showToast("查询扫码状态失败");
    }
  }

  @override
  void onClose() {
    timer?.cancel();
    super.onClose();
  }
}
