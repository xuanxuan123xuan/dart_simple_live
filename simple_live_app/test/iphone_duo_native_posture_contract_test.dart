import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native posture bridge keeps closed or unusable folds single-pane', () {
    final source =
        File('ios/Runner/IphoneDuoPostureBridge.swift').readAsStringSync();

    expect(source, contains('guard #available(iOS 27.1, *)'));
    expect(source, contains('hingeStatus == "closed"'));
    expect(source, contains('hingeStatus == "fullyOpen"'));
    expect(source, contains('minimumPaneDimension'));
    expect(source, contains('"layoutKind": "singlePane"'));
  });
}
