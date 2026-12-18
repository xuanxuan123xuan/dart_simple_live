import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/signalr_service.dart';

class SyncScanQRControlelr extends BaseController {
  static const _ohosScanChannel = MethodChannel('simple_live/ohos_scan');
  final GlobalKey qrKey = GlobalKey(debugLabel: 'QR');
  QRViewController? qrController;
  StreamSubscription<Barcode>? barcodeStreamSubscription;
  final ohosScanning = false.obs;
  final ohosError = ''.obs;
  bool _handlingCode = false;

  @override
  void onReady() {
    super.onReady();
    if (Utils.isOhos) {
      startOhosScan();
    }
  }

  Future<void> startOhosScan() async {
    if (ohosScanning.value) {
      return;
    }
    ohosScanning.value = true;
    ohosError.value = '';
    try {
      final code = await _ohosScanChannel.invokeMethod<String>('scanQrCode');
      if (code == null || code.trim().isEmpty) {
        ohosError.value = '未识别到二维码内容';
        return;
      }
      final completed = await _handleCode(code);
      if (!completed && !isClosed) {
        ohosError.value = '已取消地址选择，请重新扫码';
      }
    } on PlatformException catch (e) {
      if (e.code == 'scan_cancelled') {
        if (!isClosed) Get.back();
        return;
      }
      ohosError.value = '扫码失败：${e.message ?? e.code}';
    } catch (e) {
      ohosError.value = '扫码失败：$e';
    } finally {
      ohosScanning.value = false;
    }
  }

  void onQRViewCreated(QRViewController controller) {
    qrController = controller;
    barcodeStreamSubscription =
        controller.scannedDataStream.listen((scanData) async {
      Log.d(scanData.toString());
      final code = scanData.code?.trim();
      if (_handlingCode || code == null || code.isEmpty) {
        return;
      }
      _handlingCode = true;
      var completed = false;
      try {
        await controller.pauseCamera();
        completed = await _handleCode(code);
      } catch (e) {
        Log.e('处理同步二维码失败：$e', StackTrace.current);
      } finally {
        if (!completed && !isClosed && identical(qrController, controller)) {
          try {
            await controller.resumeCamera();
          } catch (e) {
            Log.e('恢复扫码相机失败：$e', StackTrace.current);
          } finally {
            _handlingCode = false;
          }
        }
      }
    });
  }

  Future<bool> _handleCode(String code) async {
    if (isClosed) return false;
    code = code.trim();
    // 如果是远程同步房间号
    if (code.length == SignalRService.kRoomIdLength) {
      Get.offAndToNamed(
        RoutePath.kRemoteSyncRoom,
        arguments: code.toUpperCase(),
      );
      return true;
    }
    final addressList = code
        .split(';')
        .map((address) => address.trim())
        .where((address) => address.isNotEmpty)
        .toList();
    final address = addressList.length > 1
        ? await showPickerAddress(addressList)
        : addressList.firstOrNull;
    if (address == null || isClosed) return false;
    Get.back(result: address);
    return true;
  }

  Future<String?> showPickerAddress(List<String> addressList) {
    return Utils.showBottomSheet<String>(
      title: '请选择地址',
      child: ListView.builder(
        shrinkWrap: true,
        itemBuilder: (context, i) {
          return ListTile(
            title: Text(addressList[i]),
            onTap: () {
              Navigator.of(context).pop(addressList[i]);
            },
          );
        },
        itemCount: addressList.length,
      ),
    );
  }

  @override
  void onClose() {
    barcodeStreamSubscription?.cancel();

    super.onClose();
  }
}
