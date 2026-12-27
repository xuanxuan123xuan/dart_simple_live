import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/modules/live_room/player/native_player_volume.dart';

void main() {
  tearDown(() => Get.reset());
  testWidgets(
      'native volume forwards anchored changes and ignores stale sessions',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('simple_live/ios_tabs'),
        (call) async => call.method == 'configure' ? [0.0, 60.0, 0.0] : true);
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(
        const MethodChannel('simple_live/native_volume'), (call) async {
      calls.add(call);
      return call.method == 'show' ? true : null;
    });
    final tabs = IndexedController()
      ..items.assignAll(Constant.allHomePages.values);
    await tester.pumpWidget(GetMaterialApp(
        home: IosNativeTabs(
        nativeContent: true,
      enabled: true,
      controller: tabs,
      builder: (_, __) => const Scaffold(),
    )));
    await tester.pumpAndSettle();
    double? volume;
    var mutes = 0;
    var dismissals = 0;
    expect(
        await NativePlayerVolume.show(
          anchor: const Rect.fromLTWH(11, 22, 33, 44),
          value: 75,
          keepAlive: true,
          onChanged: (v) => volume = v,
          onMute: () => mutes++,
          onDismissed: () => dismissals++,
        ),
        isTrue);
    final args = calls.last.arguments as Map;
    expect(
        args['anchor'], {'x': 11.0, 'y': 22.0, 'width': 33.0, 'height': 44.0});
    expect(args['keepAlive'], isTrue);
    Future<void> event(String name, Map<String, Object> args) async {
      await messenger.handlePlatformMessage(
          'simple_live/native_volume',
          const StandardMethodCodec().encodeMethodCall(MethodCall(name, args)),
          (_) {});
    }

    await event('changed', {'session': 'old', 'value': 2.0});
    expect(volume, isNull);
    await event(
        'changed', {'session': args['session'] as String, 'value': 32.0});
    await event('mute', {'session': args['session'] as String});
    await event('dismissed', {'session': args['session'] as String});
    expect(volume, 32);
    expect(mutes, 1);
    expect(dismissals, 1);
    await event('dismissed', {'session': args['session'] as String});
    expect(dismissals, 1);
    final owner = Object();
    await NativePlayerVolume.show(
      owner: owner,
      anchor: const Rect.fromLTWH(1, 2, 3, 4),
      value: 50,
      onChanged: (v) => volume = v,
      onMute: () => mutes++,
      onDismissed: () => dismissals++,
    );
    final current = calls.last.arguments as Map;
    await NativePlayerVolume.dismiss(owner: Object());
    await event('dismissed', {'session': args['session'] as String});
    expect(dismissals, 1);
    expect(calls.last.method, 'show');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(calls.last.method, 'dismiss');
    expect(calls.last.arguments, {'session': current['session']});
    expect(dismissals, 2);
  });
}
