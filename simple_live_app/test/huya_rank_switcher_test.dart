import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/widgets/huya_rank_switcher.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  testWidgets('rank tabs tap, swipe and scroll inside the room tab view',
      (tester) async {
    final changes = <HuyaRankType>[];
    final selected = ValueNotifier(HuyaRankType.interaction);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 440,
          child: DefaultTabController(
            length: 2,
            child: TabBarView(children: [
              ValueListenableBuilder(
                valueListenable: selected,
                builder: (context, type, _) => HuyaRankSwitcher(
                  selected: type,
                  onSelected: (value) {
                    changes.add(value);
                    selected.value = value;
                  },
                  child: ListView.builder(
                    itemCount: 50,
                    itemExtent: 50,
                    itemBuilder: (_, index) => Text('${type.name} $index'),
                  ),
                ),
              ),
              const Text('其他直播间标签'),
            ]),
          ),
        ),
      ),
    ));
    final y = tester.getTopLeft(find.text('互动')).dy;
    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('互动')).dy, y);
    await tester.tap(find.text('超粉'));
    await tester.pumpAndSettle();
    expect(find.text('superFans 0'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(-215, 0));
    await tester.pumpAndSettle();
    expect(find.text('guardian 0'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(215, 0),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(changes, [
      HuyaRankType.superFans,
      HuyaRankType.guardian,
      HuyaRankType.superFans
    ]);
    selected.value = HuyaRankType.vip;
    await tester.pumpAndSettle();
    expect(find.text('vip 0'), findsOneWidget);
    expect(changes, hasLength(3));
    expect(tester.takeException(), isNull);
  });
}
