import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';

void main() {
  group('AppGlassMode', () {
    test('uses stable storage values and the requested display labels', () {
      expect(
        AppGlassMode.values.map((mode) => mode.storageValue),
        ['off', 'auto', 'minimal', 'standard', 'premium'],
      );
      expect(
        AppGlassMode.values.map((mode) => mode.label),
        ['关闭', '自动', '轻量', '标准', '高质量'],
      );
    });

    test('defaults every stored value to off while glass is disabled', () {
      expect(AppGlassMode.defaultMode, AppGlassMode.off);
      expect(AppGlassMode.fromStorage(null), AppGlassMode.off);
      expect(AppGlassMode.fromStorage(''), AppGlassMode.off);
      expect(AppGlassMode.fromStorage('future-value'), AppGlassMode.off);
    });

    test('maps legacy quality values to off', () {
      for (final mode in AppGlassMode.values) {
        expect(AppGlassMode.fromStorage(mode.storageValue), AppGlassMode.off);
      }
    });
  });
}
