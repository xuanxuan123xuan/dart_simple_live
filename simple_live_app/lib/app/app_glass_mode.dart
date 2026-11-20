/// User-selectable quality for the app's liquid-glass surfaces.
///
/// The [storageValue] strings are part of the local settings format. Keep
/// them stable when adding or reordering enum values; Hive stores the string,
/// rather than the enum's index, so settings remain valid across releases.
enum AppGlassMode {
  off('off', '关闭'),
  auto('auto', '自动'),
  minimal('minimal', '轻量'),
  standard('standard', '标准'),
  premium('premium', '高质量');

  const AppGlassMode(this.storageValue, this.label);

  /// Stable value persisted to Hive and included in profile settings.
  final String storageValue;

  /// User-facing label used by the appearance settings page.
  final String label;

  /// The default for new installations and settings without this key.
  ///
  /// Liquid-glass quality selection is currently disabled. Keep the other
  /// enum values and storage keys for compatibility with older profiles.
  static const AppGlassMode defaultMode = AppGlassMode.off;

  /// Reads a persisted value without re-enabling the disabled glass effect.
  static AppGlassMode fromStorage(Object? _) => AppGlassMode.off;
}
