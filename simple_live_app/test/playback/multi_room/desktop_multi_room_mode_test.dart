import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/multi_room/desktop_multi_room_dialog.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class _Box extends Fake implements Box<String> {
  @override
  bool containsKey(dynamic key) => false;

  @override
  Iterable<String> get values => const [];

  @override
  Map<dynamic, String> toMap() => const {};
}

class _Storage extends LocalStorageService {
  _Storage() {
    settingsBox = _Box();
    shieldBox = _Box();
    shieldPresetBox = _Box();
  }

  final values = <dynamic, dynamic>{};

  @override
  T getValue<T>(dynamic key, T defaultValue) =>
      values[key] as T? ?? defaultValue;

  @override
  Future<void> setValue<T>(dynamic key, T value) async {
    values[key] = value;
  }
}

void main() {
  late LocalStorageService storage;
  setUp(() {
    storage = Get.put<LocalStorageService>(_Storage());
  });
  tearDown(() => Get.reset());
  test('unknown or missing preference asks, both modes survive reload',
      () async {
    expect(Get.put(AppSettingsController()).desktopMultiRoomMode.value, isNull);
    await storage.setValue(
        LocalStorageService.kDesktopMultiRoomMode, 'unknown');
    Get.delete<AppSettingsController>();
    var settings = Get.put(AppSettingsController());
    expect(settings.desktopMultiRoomMode.value, isNull);
    for (final mode in DesktopMultiRoomMode.values) {
      await settings.setDesktopMultiRoomMode(mode);
      Get.delete<AppSettingsController>();
      settings = Get.put(AppSettingsController());
      expect(settings.desktopMultiRoomMode.value, mode);
    }
  });

  testWidgets('cancel leaves mode unset and the picker can change either way',
      (tester) async {
    final settings = Get.put(AppSettingsController());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Container())));
    final context = tester.element(find.byType(Scaffold));
    Future<bool> choose(String label) async {
      final result = chooseDesktopMultiRoomMode(context, settings);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      return result;
    }

    expect(await choose('取消'), isFalse);
    expect(settings.desktopMultiRoomMode.value, isNull);
    for (final mode in DesktopMultiRoomMode.values) {
      expect(await choose(mode.label), isTrue);
      expect(settings.desktopMultiRoomMode.value, mode);
    }
    await tester.pump(const Duration(seconds: 1));
  });
}
