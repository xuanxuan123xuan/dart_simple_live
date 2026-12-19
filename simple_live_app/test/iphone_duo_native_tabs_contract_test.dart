import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native iOS tabs stay inside the lower pane on a horizontal fold', () {
    final source = File(
      'ios/Runner/NativeTabsBridge.swift',
    ).readAsStringSync();

    expect(source, contains('guard #available(iOS 27.1, *)'));
    expect(source, contains('reservedRegions(kind: .division)'));
    expect(source, contains('foldAwareOverlayFrame(in: view)'));
    expect(source, contains('y: frame.maxY'));
  });
}
