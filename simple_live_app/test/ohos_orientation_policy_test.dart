import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OHOS keeps the last Flutter frame centered during rotation', () {
    final source = File(
      'ohos/entry/src/main/ets/pages/Index.ets',
    ).readAsStringSync();
    expect(
      source,
      matches(RegExp(
          r'FlutterPage\(\s*\{[^}]*xComponentRenderFit:\s*RenderFit\.CENTER\b')),
    );
  });

  test('OHOS entry ability follows the system rotation lock', () {
    final source = File(
      'ohos/entry/src/main/module.json5',
    ).readAsStringSync();
    final entry = RegExp(
      r'"name"\s*:\s*"EntryAbility"([\s\S]*?)\n\s*\}',
    ).firstMatch(source);
    expect(entry, isNotNull);
    expect(
      entry!.group(1),
      contains('"orientation": "auto_rotation_restricted"'),
    );
  });
}
