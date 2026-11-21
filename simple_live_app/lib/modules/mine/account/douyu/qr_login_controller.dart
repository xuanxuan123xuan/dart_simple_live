import 'dart:async';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

enum DouyuQRStatus { loading, unscanned, scanned, authorized, expired, failed }

class DouyuQRLoginController extends GetxController {
  DouyuQRLoginController({
    DouyuPassport? passport,
    Future<bool> Function(DouyuPassport, int)? applyCredentials,
    int Function()? accountRevision,
    void Function(String)? showMessage,
    void Function()? onSaved,
  })  : _passport = passport ?? DouyuPassport(),
        _applyCredentials = applyCredentials ??
            ((passport, revision) => DouyuAccountService.instance
                .applyQrCredentials(passport, expectedRevision: revision)),
        _accountRevision = accountRevision ??
            (() => DouyuAccountService.instance.userCookieRevision),
        _showMessage = showMessage ?? SmartDialog.showToast,
        _onSaved = onSaved;

  final DouyuPassport _passport;
  final Future<bool> Function(DouyuPassport, int) _applyCredentials;
  final int Function() _accountRevision;
  final void Function(String) _showMessage;
  final void Function()? _onSaved;
  final qrcodeUrl = ''.obs;
  final qrStatus = DouyuQRStatus.loading.obs;
  Timer? _timer;
  int _generation = 0;
  int? _pollingGeneration;
  int _flowRevision = 0;
  bool _closed = false;

  @override
  void onInit() {
    super.onInit();
    unawaited(loadQrCode());
  }

  Future<void> loadQrCode() async {
    if (_closed) return;
    final generation = ++_generation;
    _flowRevision = _accountRevision();
    _timer?.cancel();
    _passport.close();
    qrcodeUrl.value = '';
    qrStatus.value = DouyuQRStatus.loading;
    try {
      final code = await _passport.generateQrCode();
      if (!_isCurrent(generation)) return;
      qrcodeUrl.value = code;
      qrStatus.value = DouyuQRStatus.unscanned;
      _timer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(pollQrStatus(generation: generation)),
      );
    } catch (_) {
      if (_isCurrent(generation)) _fail('斗鱼二维码生成失败，请刷新重试');
    }
  }

  Future<void> pollQrStatus({int? generation}) async {
    final attempt = generation ?? _generation;
    final status = qrStatus.value;
    if (!_isCurrent(attempt) ||
        _pollingGeneration == attempt ||
        (status != DouyuQRStatus.unscanned &&
            status != DouyuQRStatus.scanned)) {
      return;
    }
    final revision = _flowRevision;
    if (_accountRevision() != revision) {
      _fail('斗鱼账号已变化，请刷新二维码');
      return;
    }

    _pollingGeneration = attempt;
    try {
      final result = await _passport.poll();
      if (!_isCurrent(attempt)) return;
      switch (result) {
        case DouyuQrStatus.waiting:
          break;
        case DouyuQrStatus.scanned:
          qrStatus.value = DouyuQRStatus.scanned;
        case DouyuQrStatus.expired:
          _timer?.cancel();
          qrcodeUrl.value = '';
          qrStatus.value = DouyuQRStatus.expired;
        case DouyuQrStatus.authorized:
          _timer?.cancel();
          if (_accountRevision() != revision) {
            _fail('斗鱼账号已变化，请刷新二维码');
            return;
          }
          final saved = await _applyCredentials(_passport, revision);
          if (!_isCurrent(attempt)) return;
          if (!saved) {
            _fail('斗鱼登录凭据未保存，请刷新二维码重试');
            return;
          }
          _passport.close();
          qrcodeUrl.value = '';
          qrStatus.value = DouyuQRStatus.authorized;
          _showMessage('斗鱼账号登录成功');
          if (_onSaved != null) {
            _onSaved();
          } else if (Get.currentRoute == RoutePath.kDouyuQRLogin) {
            Get.back();
          }
      }
    } catch (_) {
      if (_isCurrent(attempt)) _fail('斗鱼扫码登录失败，请刷新二维码重试');
    } finally {
      if (_pollingGeneration == attempt) _pollingGeneration = null;
    }
  }

  void _fail(String message) {
    _timer?.cancel();
    _passport.close();
    qrcodeUrl.value = '';
    qrStatus.value = DouyuQRStatus.failed;
    _showMessage(message);
  }

  bool _isCurrent(int generation) => !_closed && generation == _generation;

  @override
  void onClose() {
    _closed = true;
    _generation++;
    _timer?.cancel();
    _passport.close();
    super.onClose();
  }
}
