import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';

void main() {
  group('IphoneDuoLayoutState', () {
    test('parses a top and bottom book layout from the native payload', () {
      final state = IphoneDuoLayoutState.fromMap({
        'supported': true,
        'layoutKind': 'verticalBook',
        'posture': 'partiallyOpen',
        'divisionAxis': 'horizontal',
        'divisionFrame': [0, 420, 402, 12],
        'primaryPane': [0, 0, 402, 420],
        'secondaryPane': [0, 432, 402, 420],
        'hingeAngle': 1.57,
        'hingeStatus': 'partiallyOpen',
      });

      expect(state.supported, isTrue);
      expect(state.isBookMode, isTrue);
      expect(state.divisionAxis, 'horizontal');
      expect(state.primaryPane, const Rect.fromLTWH(0, 0, 402, 420));
      expect(state.secondaryPane, const Rect.fromLTWH(0, 432, 402, 420));
      expect(state.hingeAngle, 1.57);
    });

    test('unknown or single-pane payloads do not enter book mode', () {
      final singlePane = IphoneDuoLayoutState.fromMap({
        'supported': true,
        'layoutKind': 'singlePane',
        'posture': 'flat',
      });
      final unknown = IphoneDuoLayoutState.fromMap(const {});

      expect(singlePane.isBookMode, isFalse);
      expect(singlePane.kind, IphoneDuoLayoutKind.singlePane);
      expect(unknown.kind, IphoneDuoLayoutKind.unknown);
      expect(unknown.isBookMode, isFalse);
    });

    test('recognizes a left and right horizontal book layout', () {
      final state = IphoneDuoLayoutState.fromMap({
        'supported': true,
        'layoutKind': 'horizontalSplit',
        'divisionAxis': 'vertical',
        'divisionFrame': [402, 0, 12, 844],
        'primaryPane': [0, 0, 402, 844],
        'secondaryPane': [414, 0, 402, 844],
      });

      expect(state.isBookMode, isTrue);
      expect(state.isHorizontalBookMode, isTrue);
      expect(state.isVerticalBookMode, isFalse);
    });

    test('serializes pane geometry using logical point rectangles', () {
      const state = IphoneDuoLayoutState(
        kind: IphoneDuoLayoutKind.verticalBook,
        divisionFrame: Rect.fromLTWH(0, 420, 402, 12),
        primaryPane: Rect.fromLTWH(0, 0, 402, 420),
        secondaryPane: Rect.fromLTWH(0, 432, 402, 420),
        supported: true,
      );

      expect(state.toMap()['divisionFrame'], [0, 420, 402, 12]);
      expect(state.toMap()['primaryPane'], [0, 0, 402, 420]);
      expect(state.toMap()['secondaryPane'], [0, 432, 402, 420]);
    });
  });
}
