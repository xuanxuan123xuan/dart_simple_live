import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';

void main() {
  testWidgets('slider and buttons use the same steps and include max', (
    tester,
  ) async {
    final updates = <int>[];
    await _pumpSetting(
      tester,
      SettingsNumber(
        title: '动态保留数量',
        value: 19,
        min: 3,
        max: 20,
        step: 5,
        unit: '条',
        onChanged: updates.add,
      ),
    );

    await tester.tap(find.byIcon(Icons.remove));
    await tester.tap(find.byIcon(Icons.add));
    expect(updates, [18, 20]);
    updates.clear();

    await _openSetting(tester);
    final sliderFinder = find.byType(Slider);
    expect(tester.widget<Slider>(sliderFinder).divisions, 4);
    expect(tester.widget<Slider>(sliderFinder).label, '19条');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(updates, [19]);
    updates.clear();

    await _openSetting(tester);
    await tester.tap(sliderFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).label, '13条');
    expect(updates, isEmpty);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(updates, [13]);
  });

  testWidgets('formatted values follow the slider selection', (tester) async {
    final updates = <int>[];
    await _pumpSetting(
      tester,
      SettingsNumber(
        title: '字体粗细',
        value: 1,
        min: 1,
        max: 3,
        valueFormatter: (value) => const ['细', '正常', '粗'][value - 1],
        onChanged: updates.add,
      ),
    );

    expect(find.text('细'), findsOneWidget);
    await _openSetting(tester);
    final sliderFinder = find.byType(Slider);
    expect(tester.widget<Slider>(sliderFinder).label, '细');
    await tester.tap(sliderFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).label, '正常');
    expect(find.text('正常'), findsOneWidget);

    Navigator.of(tester.element(sliderFinder)).pop();
    await tester.pumpAndSettle();
    expect(updates, isEmpty);
  });

  testWidgets('confirmation can scroll into view on a narrow, short screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(240, 150);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final updates = <int>[];
    await _pumpSetting(
      tester,
      SettingsNumber(
        title: 'A long setting name that wraps on a narrow screen',
        value: 100,
        max: 100,
        onChanged: updates.add,
      ),
      textScale: 2,
    );
    await _openSetting(tester);
    expect(tester.takeException(), isNull);

    final scrollView = find.byType(SingleChildScrollView);
    final scrollable = find.descendant(
      of: scrollView,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(find.text('确定').hitTestable(), findsNothing);

    final viewport = tester.getRect(scrollView);
    await tester.dragFrom(
      viewport.centerLeft + const Offset(12, 0),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    expect(find.text('确定').hitTestable(), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(updates, [100]);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpSetting(
  WidgetTester tester,
  SettingsNumber setting, {
  double textScale = 1,
}) {
  return tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: Scaffold(body: ListView(children: [setting])),
    ),
  );
}

Future<void> _openSetting(WidgetTester tester) async {
  final tile = find.byType(ListTile);
  await tester.tapAt(tester.getTopLeft(tile) + const Offset(24, 24));
  await tester.pumpAndSettle();
}
