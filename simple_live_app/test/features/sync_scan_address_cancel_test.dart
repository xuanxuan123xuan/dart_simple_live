import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';
import 'package:simple_live_app/modules/sync/local_sync/scan_qr/sync_scan_qr_controller.dart';

class _Camera extends Fake implements QRViewController {
  final barcodes = StreamController<Barcode>();
  int pauses = 0;
  int resumes = 0;

  @override
  Stream<Barcode> get scannedDataStream => barcodes.stream;

  @override
  Future<void> pauseCamera() async {
    pauses++;
  }

  @override
  Future<void> resumeCamera() async {
    resumes++;
  }

  void scan(String code) {
    barcodes.add(Barcode(code, BarcodeFormat.qrcode, null));
  }
}

void main() {
  testWidgets('cancelling address selection resumes the scanner',
      (tester) async {
    Get.testMode = true;
    addTearDown(Get.reset);
    final scanner = SyncScanQRControlelr();
    final camera = _Camera();
    addTearDown(() async {
      scanner.onClose();
      await camera.barcodes.close();
    });
    String? result;

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Get.to<String>(
                () => const Scaffold(body: Text('扫码页')),
              );
            },
            child: const Text('打开扫码'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开扫码'));
    await tester.pumpAndSettle();
    scanner.onQRViewCreated(camera);

    const first = '192.168.0.1:23234';
    const second = '192.168.0.2:23234';
    camera.scan('$first;$second');
    await tester.pumpAndSettle();
    expect(find.text('请选择地址'), findsOneWidget);
    expect(camera.pauses, 1);
    expect(camera.resumes, 0);

    Get.back<String>();
    await tester.pumpAndSettle();
    expect(find.text('扫码页'), findsOneWidget);
    expect(camera.resumes, 1);
    expect(result, isNull);

    camera.scan('$first;$second');
    await tester.pumpAndSettle();
    await tester.tap(find.text(second));
    await tester.pumpAndSettle();
    expect(result, second);
    expect(camera.pauses, 2);
    expect(camera.resumes, 1);
    expect(find.text('打开扫码'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelling the OHOS address picker allows a new system scan',
      (tester) async {
    Get.testMode = true;
    addTearDown(Get.reset);
    const channel = MethodChannel('simple_live/ohos_scan');
    final messenger = tester.binding.defaultBinaryMessenger;
    var scanCount = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'scanQrCode');
      scanCount++;
      return '192.168.0.1:23234;192.168.0.2:23234';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final scanner = SyncScanQRControlelr();
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: TextButton(
            onPressed: scanner.startOhosScan,
            child: const Text('启动系统扫码'),
          ),
        ),
      ),
    );
    for (var attempt = 1; attempt <= 2; attempt++) {
      await tester.tap(find.text('启动系统扫码'));
      await tester.pumpAndSettle();
      expect(find.text('请选择地址'), findsOneWidget);
      expect(scanCount, attempt);
      Get.back<String>();
      await tester.pumpAndSettle();
      expect(scanner.ohosScanning.value, isFalse);
      expect(scanner.ohosError.value, '已取消地址选择，请重新扫码');
    }
  });
}
