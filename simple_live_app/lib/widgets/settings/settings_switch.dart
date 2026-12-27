import 'package:flutter/material.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';

class SettingsSwitch extends StatelessWidget {
  final bool value;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Function(bool) onChanged;
  const SettingsSwitch({
    required this.value,
    required this.title,
    this.subtitle,
    this.leading,
    required this.onChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleText = Text(title, style: theme.textTheme.bodyLarge);
    final subtitleText = subtitle == null
        ? null
        : Text(subtitle!,
            style: theme.textTheme.bodySmall!.copyWith(
              color: IosNativeTabs.navigationOnly || theme.iosGlass != null
                  ? theme.colorScheme.onSurfaceVariant
                  : Colors.grey,
            ));
    return GlassSwitchTile(
      secondary: leading,
      title: titleText,
      shape: RoundedRectangleBorder(
        borderRadius: AppStyle.radius8,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      contentPadding: AppStyle.edgeInsetsL16.copyWith(right: 8),
      subtitle: subtitleText,
      value: value,
      onChanged: onChanged,
    );
  }
}

/// Preserves each existing row's content and layout outside the iOS session.
/// The text and native switch have separate hit areas and one VoiceOver label.
class GlassSwitchTile extends StatelessWidget {
  const GlassSwitchTile({
    required this.value,
    required this.onChanged,
    required this.title,
    this.subtitle,
    this.secondary,
    this.contentPadding,
    this.shape,
    this.trackOutlineColor,
    super.key,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Text title;
  final Text? subtitle;
  final Widget? secondary;
  final EdgeInsetsGeometry? contentPadding;
  final ShapeBorder? shape;
  final WidgetStateProperty<Color?>? trackOutlineColor;

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).iosGlass == null) {
      return SwitchListTile(
        secondary: secondary,
        title: title,
        subtitle: subtitle,
        shape: shape,
        contentPadding: contentPadding,
        trackOutlineColor: trackOutlineColor,
        value: value,
        onChanged: onChanged,
      );
    }
    final change = onChanged;
    final label = [title.data, subtitle?.data].nonNulls.join('，');
    return Row(
      children: [
        Expanded(
          child: ExcludeSemantics(
            child: ListTile(
              leading: secondary,
              title: title,
              subtitle: subtitle,
              contentPadding: contentPadding,
              enabled: change != null,
              onTap: change == null ? null : () => change(!value),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: SizedBox(
            width: 64,
            height: 44,
            child: IosGlassSwitch(
              value: value,
              onChanged: change,
              semanticLabel: label,
              fallback: Semantics(
                label: label,
                child: Switch.adaptive(value: value, onChanged: change),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
