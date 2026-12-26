import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

class SettingsMenu<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Map<T, String> valueMap;
  final T value;

  final Function(T)? onChanged;
  const SettingsMenu({
    required this.title,
    required this.value,
    required this.valueMap,
    this.subtitle,
    this.onChanged,
    Key? key,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.iosGlass;
    final secondary =
        glass == null ? Colors.grey : theme.colorScheme.onSurfaceVariant;
    final label = Text(
      valueMap[value]?.tr ?? "当前平台不可用",
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium!.copyWith(color: secondary),
    );
    return ListTile(
      visualDensity: VisualDensity.compact,
      title: Text(
        title,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: AppStyle.radius8,
      ),
      contentPadding: AppStyle.edgeInsetsL16.copyWith(right: 8),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: theme.textTheme.bodySmall!.copyWith(color: secondary),
            ),
      trailing: IosGlassButton(
        width: 140,
        action: IosAction(
          valueMap[value]?.tr ?? '当前平台不可用',
          '',
          null,
          showLabel: true,
          children: onChanged == null
              ? const []
              : [
                  for (final entry in valueMap.entries)
                    IosAction(
                        entry.value.tr, '', () => onChanged?.call(entry.key),
                        selected: entry.key == value),
                ],
        ),
        fallback: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: glass == null
                  ? label
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .36,
                      ),
                      child: label,
                    ),
            ),
            AppStyle.hGap4,
            Icon(
              glass == null ? Icons.chevron_right : Icons.unfold_more_rounded,
              color: secondary,
              size: glass == null ? null : 18,
            ),
          ],
        ),
      ),
      onTap: onChanged == null ? null : () => openMenu(context),
    );
  }

  Future<void> openMenu(BuildContext context) async {
    final entries = valueMap.entries.toList();
    final native = await IosPanel.show(
      title: title,
      items: [
        for (var i = 0; i < entries.length; i++)
          {
            'id': '$i',
            'label': entries[i].value.tr,
            'selected': entries[i].key == value
          },
      ],
    );
    if (native.handled) {
      final index = int.tryParse(native.action ?? '');
      if (index != null && index >= 0 && index < entries.length) {
        onChanged?.call(entries[index].key);
      }
      return;
    }
    if (!context.mounted) return;
    Utils.showModalBottomSheetSafe(
      context: context,
      showDragHandle: true,
      useSafeArea: true, //useSafeArea似乎无效
      builder: (_) => Utils.bottomSheetSafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioGroup<T>(
                groupValue: valueMap.containsKey(value) ? value : null,
                onChanged: (selected) {
                  Get.back();
                  if (selected != null) onChanged?.call(selected as T);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: valueMap.keys
                      .map(
                        (e) => RadioListTile(
                          value: e,
                          title: Text(
                            (valueMap[e]?.tr) ?? "???",
                            style: Get.textTheme.bodyMedium,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
