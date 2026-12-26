import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';

void main() {
  testWidgets('search fallback preserves Chinese input and reports edits',
      (tester) async {
    final changes = <String>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: IosSearchInput(
      placeholder: '搜索主播、房间号或平台',
      initialText: '初始',
      onChanged: changes.add,
    ))));
    expect(find.text('初始'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '张三');
    expect(changes, ['张三']);
    await tester.enterText(find.byType(TextField), '');
    expect(changes, ['张三', '']);
  });

  testWidgets('disabled switch remains disabled in fallback', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: IosGlassSwitch(
      value: true,
      onChanged: null,
      semanticLabel: '平台显示',
      fallback: Switch(value: true, onChanged: null),
    ))));
    final toggle = tester.widget<Switch>(find.byType(Switch));
    expect(toggle.value, isTrue);
    expect(toggle.onChanged, isNull);
  });
}
