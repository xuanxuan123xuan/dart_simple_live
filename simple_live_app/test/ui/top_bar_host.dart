import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simulates the per-platform-view half of the Runner protocol.
class TopBarHost {
  TopBarHost(this.tester) {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method != 'create') return null;
      expect(call.arguments['viewType'], 'simple_live/ios_top_bar');
      if (failCreate) throw PlatformException(code: 'unavailable');
      creation = const StandardMessageCodec().decodeMessage(
        ByteData.sublistView(call.arguments['params'] as Uint8List),
      ) as Map;
      channel =
          MethodChannel('simple_live/ios_top_bar/${call.arguments["id"]}');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'apply') {
          state = call.arguments as Map;
          if (!available) return false;
          if (delay != null) {
            final pending = delay!;
            delay = null;
            return pending.future;
          }
          return height;
        }
        return available;
      });
      return null;
    });
  }

  final WidgetTester tester;
  TestDefaultBinaryMessenger get messenger =>
      tester.binding.defaultBinaryMessenger;
  late MethodChannel channel;
  late Map creation;
  late Map state;
  final calls = <MethodCall>[];
  bool available = true;
  bool failCreate = false;
  double height = 48;
  int event = 0;
  Completer<Object>? delay;

  Future<void> intent(String action, [Map overrides = const {}]) async {
    final args = {
      'session': state['session'],
      'page': state['page'],
      'version': state['version'],
      'action': action,
      'event': ++event,
      ...overrides
    };
    await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec()
            .encodeMethodCall(MethodCall('intent', args)),
        (_) {});
  }
}
