import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';

/// Shared treatment for controls that stay in Flutter (lists, text editing
/// and dialogs). A translucent fill and hairline avoid a live blur per row.
class IosGlassStyle extends ThemeExtension<IosGlassStyle> {
  const IosGlassStyle({
    required this.fill,
    required this.rim,
    this.reduceTransparency = false,
  });

  final Color fill;
  final Color rim;
  final bool reduceTransparency;

  ShapeDecoration get capsule => ShapeDecoration(
        color: fill,
        shape: StadiumBorder(side: BorderSide(color: rim, width: 0)),
      );

  @override
  IosGlassStyle copyWith({Color? fill, Color? rim}) =>
      IosGlassStyle(
        fill: fill ?? this.fill,
        rim: rim ?? this.rim,
        reduceTransparency: reduceTransparency,
      );

  @override
  IosGlassStyle lerp(IosGlassStyle? other, double t) => other == null
      ? this
      : IosGlassStyle(
          fill: Color.lerp(fill, other.fill, t)!,
          rim: Color.lerp(rim, other.rim, t)!,
          reduceTransparency: other.reduceTransparency,
        );
}

extension IosGlassThemeData on ThemeData {
  IosGlassStyle? get iosGlass => extension<IosGlassStyle>();
}

class IosGlassTheme extends StatelessWidget {
  const IosGlassTheme({required this.session, required this.child, super.key});

  final ValueListenable<String?> session;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable:
            Listenable.merge([session, IosNativeTabs.reduceTransparency]),
        child: child,
        builder: (context, child) {
          final base = Theme.of(context);
          // Always keep the same ancestors around the Navigator when the
          // system bar is enabled, fails to load or gets disabled in settings.
          return Theme(
            data: session.value == null
                ? base
                : _apply(
                    base,
                    MediaQuery.highContrastOf(context) ||
                        IosNativeTabs.reduceTransparency.value),
            child: child!,
          );
        },
      );

  static ThemeData _apply(ThemeData base, bool highContrast) {
    final colors = base.colorScheme;
    final dark = base.brightness == Brightness.dark;
    final glass = IosGlassStyle(
      reduceTransparency: highContrast,
      fill: highContrast
          ? colors.surfaceContainerHighest
          : colors.onSurface.withAlpha(dark ? 28 : 15),
      rim: colors.onSurface.withAlpha(highContrast ? 140 : (dark ? 57 : 32)),
    );
    final side = BorderSide(color: glass.rim, width: highContrast ? 1 : 0);
    const capsule = WidgetStatePropertyAll(StadiumBorder());
    final button = ButtonStyle(
      shape: capsule,
      side: WidgetStatePropertyAll(side),
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.selected)) {
          return colors.primaryContainer;
        }
        return glass.fill;
      }),
    );
    final input = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: side,
    );
    final active = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.disabled)) return null;
      if (states.contains(WidgetState.selected)) return colors.primary;
      return colors.onSurfaceVariant;
    });
    return base.copyWith(
      extensions: [...base.extensions.values, glass],
      textButtonTheme: TextButtonThemeData(style: button),
      elevatedButtonTheme: ElevatedButtonThemeData(style: button),
      iconButtonTheme: IconButtonThemeData(
        style: button.copyWith(
            shape: const WidgetStatePropertyAll(CircleBorder())),
      ),
      filledButtonTheme: const FilledButtonThemeData(
        style:
            ButtonStyle(shape: capsule, elevation: WidgetStatePropertyAll(0)),
      ),
      outlinedButtonTheme: const OutlinedButtonThemeData(
        style: ButtonStyle(shape: capsule),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: side,
        backgroundColor: glass.fill,
        selectedColor: colors.primaryContainer,
        elevation: 0,
      ),
      listTileTheme: base.listTileTheme.copyWith(
        selectedTileColor: colors.primary.withAlpha(dark ? 42 : 22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: glass.fill,
        border: input,
        focusedBorder: input.copyWith(
          borderSide: BorderSide(width: 1.5, color: colors.primary),
        ),
      ),
      switchTheme: base.switchTheme.copyWith(
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return null;
          if (states.contains(WidgetState.selected)) return colors.primary;
          return colors.onSurface.withAlpha(dark ? 62 : 44);
        }),
        thumbColor: const WidgetStatePropertyAll(Colors.white),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 6,
        trackShape: const RoundedRectSliderTrackShape(),
        inactiveTrackColor: colors.onSurface.withAlpha(dark ? 54 : 32),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
        thumbColor: Colors.white,
        activeTrackColor: colors.primary,
      ),
      radioTheme: base.radioTheme.copyWith(fillColor: active),
      checkboxTheme: base.checkboxTheme.copyWith(
        shape: const CircleBorder(),
        fillColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? active.resolve(states)
                : null),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: colors.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: side,
        ),
      ),
    );
  }
}
