import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabs_probe/main.dart';

void main() {
  testWidgets('native intents preserve page state and track lifecycle', (
    t,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bridge, (_) async => null);
    const codec = StandardMethodCodec();
    Future<dynamic> invoke(String method, [Object? args]) async {
      ByteData? bytes;
      final reply = messenger.handlePlatformMessage(
        bridge.name,
        codec.encodeMethodCall(MethodCall(method, args)),
        (value) => bytes = value,
      );
      await t.pump();
      await reply;
      return codec.decodeEnvelope(bytes!);
    }

    await t.pumpWidget(const MaterialApp(home: Probe(native: true)));
    await t.enterText(find.byType(TextField), 'kept');
    await invoke('insets', [0, 0, 72, 0]);
    await invoke('begin');
    for (int i = 1; i <= 100; i++) {
      final result = await invoke('select', i % 4);
      expect(result['index'], i % 4);
      expect(result['changes'], i);
      expect(result['events'], isEmpty);
      expect(find.text('C  /  ${labels[i % 4]}'), findsOneWidget);
    }
    expect(find.text('kept'), findsOneWidget);
    expect((await invoke('select', 0))['repeats'], 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect((await invoke('select', 1))['events'], contains('inactive'));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
