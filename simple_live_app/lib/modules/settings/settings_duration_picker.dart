import 'package:flutter/material.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

Future<int?> pickSettingsDuration(
  BuildContext context, {
  required String title,
  required int minutes,
}) async {
  final initialMinutes = minutes.clamp(0, 1439);
  final native = await IosPanel.show(
    title: title,
    kind: 'form',
    items: [
      {
        'id': 'minutes',
        'kind': 'duration',
        'label': title,
        'value': initialMinutes,
      },
    ],
    actions: [
      {'id': 'save', 'label': '确定'},
    ],
    validate: (values) =>
        _validDuration(values['minutes']) == null ? '请至少设置 1 分钟' : null,
  );
  if (!context.mounted) return null;
  if (native.handled) {
    return native.action == 'save'
        ? _validDuration(native.values['minutes'])
        : null;
  }
  final value = await showTimePicker(
    context: context,
    initialTime:
        TimeOfDay(hour: initialMinutes ~/ 60, minute: initialMinutes % 60),
    initialEntryMode: TimePickerEntryMode.inputOnly,
    builder: (_, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (value == null || !context.mounted) return null;
  return _validDuration(value.hour * 60 + value.minute);
}

int? _validDuration(Object? value) =>
    value is int && value >= 1 && value <= 1439 ? value : null;
