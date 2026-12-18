import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/modules/sync/local_sync/local_sync_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/services/sync_service.dart';

class _SyncService extends SyncService {
  @override
  void listenUDP() {}

  @override
  void initServer() {}
}

void main() {
  testWidgets('both sync QR sheets scroll on short displays', (tester) async {
    Get.testMode = true;
    addTearDown(Get.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 260);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _SyncService();
    service.httpRunning.value = true;
    service.ipAddress.value = '192.168.0.1;192.168.0.2';
    Get.put<SyncService>(service);
    final local = LocalSyncController(null);
    addTearDown(local.addressController.dispose);
    final room = RemoteSyncRoomController('ABC123');
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              TextButton(onPressed: local.showInfo, child: const Text('局域网')),
              TextButton(onPressed: room.showQRInfo, child: const Text('房间')),
            ],
          ),
        ),
      ),
    );

    for (final (button, title) in [('局域网', '本机信息'), ('房间', '房间信息')]) {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      final instructions = find.textContaining('建立连接后可选择需要同步的数据');
      expect(instructions.hitTestable(), findsNothing);
      await tester.drag(
          find.byType(SingleChildScrollView), const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(instructions.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      Get.back<void>();
      await tester.pumpAndSettle();
    }
  });
}
