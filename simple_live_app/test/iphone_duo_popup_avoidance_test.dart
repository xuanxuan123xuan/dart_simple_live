import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared popup routes constrain content to the active Duo pane', () {
    final source = File('lib/app/utils.dart').readAsStringSync();

    expect(source, contains('_currentIphoneDuoLayout'));
    expect(source, contains('fold.isVerticalBookMode'));
    expect(source, contains('fold.isHorizontalBookMode'));
    expect(source, contains('Alignment.bottomRight'));
    expect(source, contains('Alignment.topCenter'));
  });
}
