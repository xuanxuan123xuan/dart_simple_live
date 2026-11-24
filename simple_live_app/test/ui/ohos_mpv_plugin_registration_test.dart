import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('HarmonyOS registers the libmpv playback plugin', () {
    final entryAbility = File(
      'ohos/entry/src/main/ets/entryability/EntryAbility.ets',
    ).readAsStringSync();

    expect(
      entryAbility,
      contains("import OhosMpvPlugin from '../plugins/OhosMpvPlugin';"),
    );
    expect(
      entryAbility,
      contains('flutterEngine.getPlugins()?.add(new OhosMpvPlugin(this.context))'),
    );
  });
}
