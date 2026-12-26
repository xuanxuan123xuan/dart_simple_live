import 'package:flutter/material.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';
import 'package:simple_live_app/widgets/ios_glass_theme.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

class SettingsNumber extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String unit;
  final int value;
  final int step;
  final int min;
  final int max;
  final String? displayValue;
  final String Function(int)? valueFormatter;
  final Function(int)? onChanged;
  const SettingsNumber(
      {required this.title,
      required this.value,
      required this.max,
      this.subtitle,
      this.onChanged,
      this.step = 1,
      this.min = 0,
      this.unit = '',
      this.displayValue,
      this.valueFormatter,
      Key? key})
      : assert(min <= max),
        assert(step > 0),
        super(key: key);

  int get _lastStepIndex => (max - min + step - 1) ~/ step;

  int _valueAtStep(int index) =>
      index == _lastStepIndex ? max : min + index * step;

  double _stepIndexForValue(int number) {
    final clampedValue = number.clamp(min, max);
    if (clampedValue == max) return _lastStepIndex.toDouble();

    final lowerIndex = (clampedValue - min) ~/ step;
    final lower = _valueAtStep(lowerIndex);
    final upper = _valueAtStep(lowerIndex + 1);
    // The last interval can be shorter than step when max is off the grid.
    return lowerIndex + (clampedValue - lower) / (upper - lower);
  }

  String _formatValue(int number) =>
      (number == value ? displayValue : null) ??
      valueFormatter?.call(number) ??
      '$number$unit';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final glass = theme.iosGlass;
    final secondary =
        glass == null ? Colors.grey : theme.colorScheme.onSurfaceVariant;
    // Both step buttons share a single capsule.
    final stepStyle = glass == null
        ? null
        : IconButton.styleFrom(
            backgroundColor: Colors.transparent,
            side: BorderSide.none,
          );
    final stepIndex = _stepIndexForValue(value);
    return ListTile(
      visualDensity: VisualDensity.compact,
      title: Text(
        title,
        style: textTheme.bodyLarge,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: AppStyle.radius8,
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: textTheme.bodySmall!.copyWith(color: secondary),
            ),
      contentPadding: AppStyle.edgeInsetsL16.copyWith(right: 12),
      trailing: IosActionBar(
        width: 150,
        height: 44,
        status: _formatValue(value),
        splitAt: 1,
        actions: [
          IosAction(
              '减少$title',
              'minus',
              onChanged == null || value <= min
                  ? null
                  : () {
                      final index =
                          (stepIndex.ceil() - 1).clamp(0, _lastStepIndex);
                      onChanged?.call(_valueAtStep(index));
                    }),
          IosAction(
              '增加$title',
              'plus',
              onChanged == null || value >= max
                  ? null
                  : () {
                      final index =
                          (stepIndex.floor() + 1).clamp(0, _lastStepIndex);
                      onChanged?.call(_valueAtStep(index));
                    }),
        ],
        fallback: Container(
          decoration: glass?.capsule ??
              BoxDecoration(
                color: Colors.grey.withAlpha(25),
                borderRadius: AppStyle.radius24,
              ),
          height: glass == null ? 36 : 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                style: stepStyle,
                padding: AppStyle.edgeInsetsA4,
                constraints: const BoxConstraints(
                  minHeight: 32,
                ),
                onPressed: () {
                  final index = (stepIndex.ceil() - 1).clamp(0, _lastStepIndex);
                  onChanged?.call(_valueAtStep(index.toInt()));
                },
                icon: Icon(
                  Icons.remove,
                  color: textTheme.bodyMedium!.color!.withAlpha(150),
                ),
              ),
              Flexible(
                child: Text(
                  _formatValue(value),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium!.copyWith(color: secondary),
                ),
              ),
              IconButton(
                style: stepStyle,
                padding: AppStyle.edgeInsetsA4,
                constraints: const BoxConstraints(
                  minHeight: 32,
                ),
                onPressed: () {
                  final index =
                      (stepIndex.floor() + 1).clamp(0, _lastStepIndex);
                  onChanged?.call(_valueAtStep(index.toInt()));
                },
                icon: Icon(
                  Icons.add,
                  color: textTheme.bodyMedium!.color!.withAlpha(150),
                ),
              ),
            ],
          ),
        ),
      ),
      onTap: onChanged == null ? null : () => _openSlider(context),
    );
  }

  Future<void> _openSlider(BuildContext context) async {
    final divisions = _lastStepIndex;
    final initialValue = value.clamp(min, max).toInt();
    final initialIndex = _stepIndexForValue(initialValue);
    int? selectedIndex;
    if (IosPanel.available && divisions > 0 && divisions <= 5000) {
      var moved = false;
      final panel = await IosPanel.show(
        title: title,
        items: [
          {
            'id': 'value',
            'label': title,
            'kind': 'slider',
            'value': initialIndex,
            'min': 0,
            'max': divisions,
            'step': 1,
            'displayValue': _formatValue(initialValue),
            'labels': [
              for (var i = 0; i <= divisions; i++) _formatValue(_valueAtStep(i))
            ],
          }
        ],
        actions: [
          {'id': 'ok', 'label': '确定'}
        ],
        onChange: (id, _) {
          if (id == 'value') moved = true;
        },
      );
      if (panel.handled) {
        final selected = panel.values['value'];
        if (panel.action == 'ok' && selected is num && context.mounted) {
          onChanged?.call(moved
              ? _valueAtStep(selected.round().clamp(0, divisions))
              : initialValue);
        }
        return;
      }
      if (!context.mounted) return;
    }
    final result = await Utils.showModalBottomSheetSafe<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => Utils.bottomSheetSafeArea(
        child: SingleChildScrollView(
          primary: false,
          child: StatefulBuilder(
            builder: (sheetContext, setState) {
              final titleStyle = Theme.of(sheetContext).textTheme.titleMedium;
              final index = selectedIndex;
              final sliderIndex = index?.toDouble() ?? initialIndex;
              // Keep stored values between steps until the user moves the slider.
              final selectedValue =
                  index == null ? initialValue : _valueAtStep(index);
              final selectedLabel = _formatValue(selectedValue);
              final ValueChanged<double>? update = divisions == 0 ||
                      onChanged == null
                  ? null
                  : (index) => setState(() => selectedIndex = index.round());
              void confirm() => Navigator.of(sheetContext).pop(selectedValue);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: AppStyle.edgeInsetsH16,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(title, style: titleStyle),
                        Text(selectedLabel, style: titleStyle),
                      ],
                    ),
                  ),
                  IosGlassSlider(
                    value: sliderIndex,
                    max: divisions.toDouble(),
                    divisions: divisions,
                    onChanged: update,
                    semanticLabel: title,
                    semanticValue: selectedLabel,
                    fallback: Slider(
                      value: sliderIndex,
                      max: divisions.toDouble(),
                      divisions: divisions == 0 ? null : divisions,
                      label: selectedLabel,
                      semanticFormatterCallback: (index) {
                        final reportedIndex = index.round();
                        return reportedIndex == sliderIndex.round()
                            ? selectedLabel
                            : _formatValue(_valueAtStep(reportedIndex));
                      },
                      onChanged: update,
                    ),
                  ),
                  Padding(
                    padding: AppStyle.edgeInsetsH16,
                    child: IosActionBar(
                      actions: [IosAction('确定', '', confirm, showLabel: true)],
                      fallback: TextButton(
                        onPressed: confirm,
                        child: const Text('确定'),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (result != null && context.mounted) onChanged?.call(result);
  }
}
