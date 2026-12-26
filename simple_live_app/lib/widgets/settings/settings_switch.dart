import 'package:flutter/material.dart';
import 'package:simple_live_app/app/app_style.dart';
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
              color: theme.iosGlass == null
                  ? Colors.grey
                  : theme.colorScheme.onSurfaceVariant,
            ));
    if (theme.iosGlass != null) {
      // Keep the tappable text outside the platform view's gesture arena.
      // VoiceOver only needs the labelled switch, even when UIKit fails.
      final label = subtitle == null ? title : '$title，$subtitle';
      return Row(
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: ListTile(
                leading: leading,
                title: titleText,
                subtitle: subtitleText,
                onTap: () => onChanged(!value),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: IosGlassSwitch(
              value: value,
              onChanged: onChanged,
              semanticLabel: label,
              fallback: Semantics(
                label: label,
                child: Switch.adaptive(value: value, onChanged: onChanged),
              ),
            ),
          ),
        ],
      );
    }
    return SwitchListTile(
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
