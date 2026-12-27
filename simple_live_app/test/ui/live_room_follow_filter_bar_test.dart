import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_follow_filter_bar.dart';

void main() {
  testWidgets('follow lists slide in both directions below the fixed filter', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 240));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var selectedIndex = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => LiveRoomFollowFilterView(
            selectedIndex: selectedIndex,
            onSelected: (index) => setState(() => selectedIndex = index),
            listBuilder: (_, index) => ListView(
              key: PageStorageKey(index),
              children: [
                SizedBox(key: ValueKey('user-$index'), height: 48),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('全部'), findsOneWidget);
    expect(find.text('直播中'), findsOneWidget);
    expect(find.text('未开播'), findsOneWidget);
    final filter =
        find.byKey(const ValueKey('live-room-follow-filter-fallback'));
    final filterRect = tester.getRect(filter);
    expect(filterRect.width, closeTo(344, 0.01));
    final segmentInkWells = tester.widgetList<InkWell>(find.byType(InkWell));
    expect(segmentInkWells, hasLength(4));
    for (final inkWell in segmentInkWells) {
      expect(inkWell.borderRadius, BorderRadius.circular(20));
    }
    Rect item(int index) => tester.getRect(find.byKey(ValueKey('user-$index')));
    expect(item(0).top - filterRect.bottom, closeTo(12, 0.01));

    await tester.tap(find.text('直播中'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(item(0).left, lessThan(0));
    expect(item(1).left, inExclusiveRange(0, 360));
    expect(tester.getRect(filter), filterRect);
    await tester.pumpAndSettle();
    expect(item(1).left, 0);

    await tester.tap(find.text('全部'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(item(0).left, inExclusiveRange(-360, 0));
    expect(item(1).left, greaterThan(0));
    await tester.pumpAndSettle();
    expect(item(0).left, 0);

    await tester.tap(find.text('未开播'));
    await tester.pumpAndSettle();
    expect(selectedIndex, 2);
    expect(item(2).left, 0);

    await tester.tap(find.text('全部'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.text('直播中'));
    await tester.pumpAndSettle();
    expect(item(1).left, 0);
  });

  testWidgets('filters keep independent scroll offsets and pull to refresh', (
    tester,
  ) async {
    var selectedIndex = 2;
    int? refreshed;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => LiveRoomFollowFilterView(
            selectedIndex: selectedIndex,
            onSelected: (index) => setState(() => selectedIndex = index),
            listBuilder: (_, index) => RefreshIndicator(
              onRefresh: () async {
                refreshed = index;
              },
              child: ListView(
                primary: false,
                key: PageStorageKey(index),
                children: [
                  SizedBox(key: ValueKey('list-$index'), height: 1600),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    double top(int index) =>
        tester.getTopLeft(find.byKey(ValueKey('list-$index'))).dy;
    final initialTop = top(2);
    await tester.drag(find.byType(ListView), const Offset(0, -120));
    await tester.pumpAndSettle();
    final scrolledTop = top(2);
    expect(scrolledTop, lessThan(initialTop));

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(top(0), initialTop);
    expect(refreshed, isNull);
    await tester.drag(find.byType(ListView), const Offset(0, 380));
    await tester.pumpAndSettle();
    expect(refreshed, 0);

    await tester.tap(find.text('未开播'));
    await tester.pumpAndSettle();
    expect(top(2), scrolledTop);
  });

  testWidgets('sheet fits one item and can filter unconfirmed streams',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: StatefulBuilder(
            builder: (context, setState) => LiveRoomFollowFilterView(
                  selectedIndex: selected,
                  onSelected: (value) => setState(() => selected = value),
                  shrinkWrap: true,
                  tagMenu: const Icon(Icons.label),
                  listBuilder: (_, index) =>
                      ListView(shrinkWrap: true, children: [
                    SizedBox(height: 60, child: Text('结果 $index')),
                  ]),
                )),
      ),
    )));
    expect(tester.getSize(find.byType(LiveRoomFollowFilterView)).height, 120);
    await tester.tap(find.text('未确认'));
    await tester.pumpAndSettle();
    expect(find.text('结果 3'), findsOneWidget);
    expect(find.byIcon(Icons.label), findsOneWidget);
  });
}
