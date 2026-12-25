import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_follow_filter.dart';

void main() {
  testWidgets('follow pages support swipes, taps, refresh and hold inside room tabs',
      (tester) async {
    final selected = ValueNotifier(0);
    addTearDown(selected.dispose);
    var refreshed = -1;
    var held = -1;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DefaultTabController(
          length: 2,
          child: TabBarView(children: [
            ValueListenableBuilder<int>(
              valueListenable: selected,
              builder: (_, index, child) => LiveRoomFollowPages(
                selectedIndex: index,
                onChanged: (page) => selected.value = page,
                listBuilder: (_, page) => RefreshIndicator(
                  onRefresh: () async {
                    refreshed = page;
                  },
                  child: ListView.builder(
                    key: PageStorageKey(page),
                    primary: false,
                    itemExtent: 60,
                    itemCount: 40,
                    itemBuilder: (_, row) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () => held = page,
                      child: Text('$page-$row'),
                    ),
                  ),
                ),
              ),
            ),
            const Text('外层页面'),
          ]),
        ),
      ),
    ));
    final filter = find.byType(LiveRoomFollowFilter);
    final list = find.byType(ListView);
    expect(tester.getTopLeft(list).dy - tester.getBottomLeft(filter).dy, 12);
    await tester.drag(find.byType(ListView), const Offset(0, -310));
    await tester.pumpAndSettle();
    final previousY = tester.getTopLeft(find.text('0-8')).dy;
    await tester.drag(find.byType(ListView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(selected.value, 1);
    expect(find.text('外层页面'), findsNothing);
    await tester.longPress(find.text('1-0'));
    expect(held, 1);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(refreshed, 1);
    await tester.tap(find.text('未开播'));
    await tester.pumpAndSettle();
    expect(find.text('2-0'), findsOneWidget);
    selected.value = 0;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('0-8')).dy, closeTo(previousY, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('follow filter keeps a rounded, shadow-free sliding indicator', (
    tester,
  ) async {
    var selectedIndex = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 330,
            child: StatefulBuilder(
              builder: (context, setState) => LiveRoomFollowFilter(
                selectedIndex: selectedIndex,
                onChanged: (index) => setState(() => selectedIndex = index),
              ),
            ),
          ),
        ),
      ),
    );

    final filter = find.byType(LiveRoomFollowFilter);
    final indicator = find.descendant(
      of: find.byType(AnimatedAlign),
      matching: find.byType(DecoratedBox),
    );

    void expectRoundedWithoutShadows() {
      final boxes = tester.widgetList<DecoratedBox>(
        find.descendant(of: filter, matching: find.byType(DecoratedBox)),
      );
      expect(boxes, hasLength(2));
      for (final box in boxes) {
        final decoration = box.decoration as ShapeDecoration;
        expect(decoration.shape, isA<StadiumBorder>());
        expect(decoration.shadows, isNull);
      }
    }

    double indicatorCenter() => tester.getCenter(indicator).dx;

    expectRoundedWithoutShadows();
    expect(indicatorCenter(), closeTo(tester.getCenter(find.text('全部')).dx, 1));
    for (final label in ['直播中', '未开播', '全部']) {
      final start = indicatorCenter();
      final target = tester.getCenter(find.text(label)).dx;
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(indicatorCenter(), isNot(closeTo(start, 1)));
      expect(indicatorCenter(), isNot(closeTo(target, 1)));
      expectRoundedWithoutShadows();

      await tester.pumpAndSettle();
      expect(indicatorCenter(), closeTo(target, 1));
      expectRoundedWithoutShadows();
    }
  });

  testWidgets('sheet fits one item and can filter unconfirmed streams',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: StatefulBuilder(
            builder: (context, setState) => LiveRoomFollowPages(
                  selectedIndex: selected,
                  onChanged: (value) => setState(() => selected = value),
                  shrinkWrap: true,
                  tagMenu: const Icon(Icons.label),
                  listBuilder: (_, index) =>
                      ListView(shrinkWrap: true, children: [
                    SizedBox(height: 60, child: Text('结果 $index')),
                  ]),
                )),
      ),
    )));
    expect(tester.getSize(find.byType(LiveRoomFollowPages)).height, lessThan(140));
    await tester.tap(find.text('未确认'));
    await tester.pumpAndSettle();
    expect(find.text('结果 3'), findsOneWidget);
    expect(find.byIcon(Icons.label), findsOneWidget);
    final filter = find.byType(LiveRoomFollowFilter);
    final list = find.byType(ListView);
    expect(tester.getTopLeft(list).dy - tester.getBottomLeft(filter).dy, 12);
  });
}
