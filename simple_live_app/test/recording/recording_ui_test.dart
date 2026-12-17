import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_recording_coordinator.dart';
import 'package:simple_live_app/modules/recordings/recording_menu_tile.dart';
import 'package:simple_live_app/modules/recordings/recording_preferences.dart';
import 'package:simple_live_app/modules/recordings/recording_session_tile.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

class _RecordingSettings extends LocalStorageService {
  final _values = <Object?, Object?>{};

  @override
  T getValue<T>(dynamic key, T defaultValue) =>
      _values.containsKey(key) ? _values[key] as T : defaultValue;

  @override
  Future<void> setValue<T>(dynamic key, T value) async {
    _values[key] = value;
  }
}

class _RoomRecording extends LiveRoomRecordingCoordinator {
  _RoomRecording()
      : super(
            player: () => throw StateError('No native player'),
            roomId: () => '1',
            roomTitle: () => 'room',
            platform: () => 'test',
            canRecord: () => true,
            danmakuVisible: () => true);
  bool enabled = false, working = false;
  int toggles = 0;
  int stops = 0;
  @override
  bool get active => enabled;
  @override
  bool get busy => working;
  @override
  Future<void> toggle(BuildContext context) async {
    toggles++;
  }

  @override
  Future<void> stop({String reason = 'test'}) async {
    stops++;
  }

  @override
  Future<void> close() async {
    enabled = false;
    await super.close();
  }
}

void main() {
  testWidgets('late capture errors cannot stop an inactive or closed room',
      (tester) async {
    final recording = _RoomRecording();
    recording.capture.onError!(StateError('late frame'), StackTrace.current);
    expect(recording.stops, 0);
    await recording.close();
    final stops = recording.stops;
    recording.capture.onError!(StateError('old callback'), StackTrace.current);
    expect(recording.stops, stops);
  });

  testWidgets('More menu switch closes menu before starting or stopping',
      (tester) async {
    final recording = _RoomRecording();
    var closed = 0;
    await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
            body: RecordingMenuTile(
                recording: recording, closeMenu: () => closed++))));
    expect(find.text('录制直播'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump(const Duration(milliseconds: 1));
    expect(closed, 1);
    expect(recording.toggles, 1);
    recording.enabled = true;
    recording.notifyListeners();
    await tester.pump(const Duration(milliseconds: 1));
    expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, true);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump(const Duration(milliseconds: 1));
    expect(recording.toggles, 2);
    await tester.pumpWidget(const SizedBox());
    await recording.close();
    Get.reset();
  });

  testWidgets('saved video and danmaku can compose later and export materials',
      (tester) async {
    final session = RecordingSession(
        id: 'test',
        directory: '/recordings/test',
        roomId: '1',
        roomTitle: 'room',
        platform: 'test',
        mode: RecordingMode.videoWithDanmaku,
        createdAt: DateTime(2026),
        status: RecordingStatus.complete,
        outputPath: 'recording.mp4',
        timelineConfirmed: true);
    var composed = 0, materials = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: RecordingSessionTile(
      session: session,
      onCompose: () => composed++,
      onShareMaterials: () => materials++,
      onDelete: () {},
      onExport: () {},
      onCancelExport: () {},
      onShare: () {},
      onSaveAs: () {},
      onPlay: () {},
    ))));
    await tester.tap(find.text('合成弹幕'));
    await tester.tap(find.text('导出弹幕素材'));
    expect(composed, 1);
    expect(materials, 1);
  });

  group('recording dialogs', () {
    late LocalStorageService storage;

    setUp(() {
      Get.testMode = true;
      storage = Get.put<LocalStorageService>(_RecordingSettings());
    });

    tearDown(() async {
      Utils.hideRightDialog();
      Get.reset();
    });

    Future<void> openModeChooser(WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppStyle.lightTheme,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                chooseRecordingMode(context);
              },
              child: const Text('open recording mode'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open recording mode'));
      await tester.pumpAndSettle();
    }

    testWidgets('recording mode chooser uses the glass dialog route',
        (tester) async {
      await openModeChooser(tester);

      expect(find.byType(GlassOverlaySurface), findsOneWidget);
      expect(
        find.byKey(GlassOverlaySurface.readabilityLayerKey),
        findsOneWidget,
      );

      expect(find.text('自动合成弹幕'), findsOneWidget);
      await tester.tap(find.text('视频＋弹幕数据'));
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(
        storage.getValue<String>('RecordingMode', ''),
        RecordingMode.videoWithDanmaku.name,
      );
    },
        variant: const TargetPlatformVariant({
          TargetPlatform.windows,
          TargetPlatform.linux,
        }));

    testWidgets('unsupported danmaku recording modes fall back to video only',
        (tester) async {
      await storage.setValue('RecordingMode', RecordingMode.burnDanmaku.name);
      await openModeChooser(tester);

      expect(find.text('仅视频'), findsOneWidget);
      expect(find.text('视频＋弹幕数据'), findsNothing);
      expect(find.text('自动合成弹幕'), findsNothing);
      final group = tester.widget<RadioGroup<RecordingMode>>(
        find.byType(RadioGroup<RecordingMode>),
      );
      expect(group.groupValue, RecordingMode.videoOnly);

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(storage.getValue<String>('RecordingMode', ''), 'videoOnly');

      final recording = _RoomRecording();
      await expectLater(
        recording.start(RecordingMode.burnDanmaku),
        throwsStateError,
      );
      await recording.close();
    },
        variant: const TargetPlatformVariant({
          TargetPlatform.android,
          TargetPlatform.iOS,
          TargetPlatform.macOS,
        }));

    testWidgets('delete confirmation uses the glass dialog route',
        (tester) async {
      var deleted = false;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppStyle.lightTheme,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final confirmed = await Utils.showDialogSafe<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('删除录制'),
                    content: const Text('确定删除录制文件吗？'),
                    actions: [
                      TextButton(
                        onPressed: () =>
                            Navigator.of(dialogContext).pop(false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () =>
                            Navigator.of(dialogContext).pop(true),
                        child: const Text('删除'),
                      ),
                    ],
                  ),
                );
                deleted = confirmed == true;
              },
              child: const Text('open delete confirmation'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open delete confirmation'));
      await tester.pumpAndSettle();
      expect(find.byType(GlassOverlaySurface), findsOneWidget);
      expect(
        find.byKey(GlassOverlaySurface.readabilityLayerKey),
        findsOneWidget,
      );

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(deleted, isFalse);
    });
  });
}
