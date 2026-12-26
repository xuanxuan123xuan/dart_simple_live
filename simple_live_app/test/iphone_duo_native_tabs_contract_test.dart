import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native top bars allow glass to paint beyond their hit area', () {
    final source = File('ios/Runner/NativeTopBar.swift').readAsStringSync();
    expect(source, isNot(contains('root.clipsToBounds = true')));
    expect(source, isNot(contains('root.layer.masksToBounds = true')));
    // A pressed button's transformed frame must not drive toolbar layout.
    expect(source, isNot(contains('searchButton?.frame')));
    expect(source, isNot(contains('backButton?.frame')));
    expect(source, isNot(contains('picker.frame.maxX')));
  });

  test('iPad requests bottom tabs without changing the Flutter host width', () {
    final source = File('ios/Runner/NativeTabsBridge.swift').readAsStringSync();
    final setup = source.substring(source.indexOf('let tabs = RootTabs()'),
        source.indexOf('tabs.viewControllers ='));
    expect(setup, contains('if UIDevice.current.userInterfaceIdiom == .pad'));
    expect(
        setup, contains('tabs.traitOverrides.horizontalSizeClass = .compact'));
    expect(source, isNot(contains('host.traitOverrides')));
  });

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
