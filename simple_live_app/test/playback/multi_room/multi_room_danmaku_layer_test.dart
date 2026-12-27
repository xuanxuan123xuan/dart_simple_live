import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_page.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  late AppSettingsController settings;
  late ValueNotifier<Rect?> videoRect;

  setUp(() {
    Get.testMode = true;
    settings = Get.put<AppSettingsController>(_Settings());
    videoRect = ValueNotifier(null);
  });

  tearDown(() {
    videoRect.dispose();
    Get.reset();
  });

  Widget tile(double width) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 480,
            child: MultiRoomDanmakuLayer(
              videoRect: videoRect,
              createdController: (_) {},
            ),
          ),
        ),
      );

  final screen = find.byType(DanmakuScreen);
  testWidgets('waits for a real texture and fits portrait video between bars',
      (tester) async {
    await tester.pumpWidget(tile(480));
    expect(screen, findsNothing);
    videoRect.value = const Rect.fromLTWH(0, 0, 1, 1);
    await tester.pump();
    expect(screen, findsNothing);

    videoRect.value = const Rect.fromLTWH(0, 0, 1080, 1920);
    await tester.pump();
    expect(tester.getRect(screen), const Rect.fromLTWH(105, 0, 270, 480));
    expect(
      tester.widget<DanmakuScreen>(screen).option.area,
      settings.resolveDanmuEffectiveArea(viewportHeight: 480),
    );
  });

  testWidgets('refits on stream rotation and tile resize', (tester) async {
    videoRect.value = const Rect.fromLTWH(0, 0, 720, 1280);
    await tester.pumpWidget(tile(640));
    expect(tester.getRect(screen), const Rect.fromLTWH(185, 0, 270, 480));

    videoRect.value = const Rect.fromLTWH(0, 0, 1280, 720);
    await tester.pump();
    expect(tester.getRect(screen), const Rect.fromLTWH(0, 60, 640, 360));

    await tester.pumpWidget(tile(320));
    expect(tester.getRect(screen), const Rect.fromLTWH(0, 150, 320, 180));
    expect(
      tester.widget<DanmakuScreen>(screen).option.lineHeight,
      settings.resolveDanmuLineHeight(viewportHeight: 180),
    );
  });
}
