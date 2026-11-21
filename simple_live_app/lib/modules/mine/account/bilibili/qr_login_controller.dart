import 'dart:async';

import 'package:dio/dio.dart';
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
  BiliBiliQRLoginController({BilibiliQrLoginClient? login})
      : _login = login ?? BilibiliQrLoginClient();

  final BilibiliQrLoginClient _login;
  CancelToken? _attempt;
  Timer? _pollTimer;

  final qrcodeUrl = "".obs;
  final qrStatus = QRStatus.loading.obs;

  @override
  void onInit() {
    super.onInit();
    unawaited(loadQRCode());
  }

  Future<void> loadQRCode() async {
    cancelLogin();
    final attempt = _attempt = CancelToken();
    qrStatus.value = QRStatus.loading;
    try {
      final challenge = await _login.generate(cancelToken: attempt);
      if (attempt.isCancelled) {
        return;
      }
      qrcodeUrl.value = challenge.url;
      qrStatus.value = QRStatus.unscanned;
      _schedulePoll(attempt, challenge.key);
    } catch (_) {
      if (!attempt.isCancelled) {
        cancelLogin();
        qrStatus.value = QRStatus.failed;
      }
    }
  }

  void _schedulePoll(CancelToken attempt, String key) {
    _pollTimer = Timer(const Duration(seconds: 3), () {
      unawaited(_poll(attempt, key));
    });
  }

  Future<void> _poll(CancelToken attempt, String key) async {
    try {
      final result = await _login.poll(key, cancelToken: attempt);
      if (attempt.isCancelled) {
        return;
      }
      final cookie = result.cookie;
      if (cookie != null) {
        final account = BiliBiliAccountService.instance;
        account.setCookie(cookie);
        await account.loadUserInfo();
        if (attempt.isCancelled) {
          return;
        }
        cancelLogin();
        if (account.logined.value) {
          Get.back();
        } else {
          qrStatus.value = QRStatus.failed;
        }
        return;
      }

      switch (result.code) {
        case 86101:
          break;
        case 86090:
          qrStatus.value = QRStatus.scanned;
        case 86038:
          cancelLogin();
          qrStatus.value = QRStatus.expired;
          return;
        default:
          throw const FormatException('Invalid Bilibili QR status');
      }
    } on DioException {
      if (attempt.isCancelled) {
        return;
      }
      SmartDialog.showToast("查询扫码状态失败");
    } catch (_) {
      if (!attempt.isCancelled) {
        cancelLogin();
        qrStatus.value = QRStatus.failed;
      }
      return;
    }
    _schedulePoll(attempt, key);
  }

  void cancelLogin() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _attempt?.cancel();
    _attempt = null;
    qrcodeUrl.value = "";
  }

  @override
  void onClose() {
    cancelLogin();
    _login.close();
    super.onClose();
  }
}
