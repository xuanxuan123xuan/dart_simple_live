import 'package:flutter/material.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

Future<String?> showSyncAddressPicker(List<String> addresses) async {
  final result = await IosPanel.show(
    title: '请选择地址',
    items: [
      for (var index = 0; index < addresses.length; index++)
        {'id': '$index', 'label': addresses[index]},
    ],
  );
  if (result.handled) {
    final index = int.tryParse(result.action ?? '');
    return index != null && index >= 0 && index < addresses.length
        ? addresses[index]
        : null;
  }
  return Utils.showBottomSheet<String>(
    title: '请选择地址',
    child: ListView.builder(
      shrinkWrap: true,
      itemCount: addresses.length,
      itemBuilder: (context, index) => ListTile(
        title: Text(addresses[index]),
        onTap: () => Navigator.of(context).pop(addresses[index]),
      ),
    ),
  );
}
