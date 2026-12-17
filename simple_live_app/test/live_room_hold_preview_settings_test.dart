import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/settings/play_settings_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

void main() {
  group('live room hold preview audio setting', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sl_hold_preview_');
      Hive.init(tempDir.path);
      Get.put(LocalStorageService());
      await LocalStorageService.instance.init();
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      await Hive.close();
      Get.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('defaults to muted preview audio when no value is stored', () {
      final controller = Get.put(AppSettingsController());

      expect(controller.liveRoomHoldPreviewAudio.value, isFalse);
    });

    testWidgets('playback settings toggle preview audio', (tester) async {
      // Hive writes use real file I/O outside the widget test's fake clock.
      await tester.runAsync(() async {
        Get.put(AppSettingsController());
        await LocalStorageService.instance.settingsBox.flush();
      });
      await tester.pumpWidget(const GetMaterialApp(home: PlaySettingsPage()));
      final toggle = find.text('长按预览时播放声音');
      await tester.scrollUntilVisible(toggle, 300);
      await tester.pumpAndSettle();
      expect(find.text('关注列表长按预览'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(toggle);
        await LocalStorageService.instance.settingsBox.flush();
      });
      await tester.pumpAndSettle();

      expect(
        AppSettingsController.instance.liveRoomHoldPreviewAudio.value,
        isTrue,
      );
      expect(
        LocalStorageService.instance.getValue(
          LocalStorageService.kLiveRoomHoldPreviewAudio,
          false,
        ),
        isTrue,
      );
    });

    test('loads and persists the preview audio preference', () async {
      await LocalStorageService.instance.setValue(
        LocalStorageService.kLiveRoomHoldPreviewAudio,
        true,
      );
      final controller = Get.put(AppSettingsController());

      expect(controller.liveRoomHoldPreviewAudio.value, isTrue);

      controller.setLiveRoomHoldPreviewAudio(false);
      await Future<void>.delayed(Duration.zero);

      expect(controller.liveRoomHoldPreviewAudio.value, isFalse);
      expect(
        LocalStorageService.instance.getValue(
          LocalStorageService.kLiveRoomHoldPreviewAudio,
          true,
        ),
        isFalse,
      );
    });
  });
}
