import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_chat_tabs.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';

void main() {
  Widget tabs(double width, List<String> names, {ValueChanged<int>? onTap}) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: MultiRoomChatTabs(
              rooms: [
                for (var i = 0; i < names.length; i++)
                  MultiRoomItem(
                    site: Sites.allSites[Constant.kBiliBili]!,
                    roomId: '$i',
                    userName: names[i],
                    face: '',
                  ),
              ],
              selectedIndex: 0,
              onSelected: onTap ?? (_) {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('short ID leaves room for a long ID on the same line',
      (tester) async {
    const names = ['A', 'BLG_very_long_streamer_name'];
    await tester.pumpWidget(tabs(352, names));
    final short = tester.getRect(find.text(names.first));
    final long = tester.getRect(find.text(names.last));
    expect(short.center.dy, long.center.dy);
    expect(long.width, greaterThan(352 / 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('three long IDs stay selectable after narrowing the panel',
      (tester) async {
    const names = ['很长很长很长的主播名字', 'BLG_another_long_ID', '第三位主播的直播间'];
    var selected = -1;
    for (final width in [480.0, 220.0]) {
      await tester.pumpWidget(tabs(width, names, onTap: (i) => selected = i));
      final row = tester.getRect(find.byType(MultiRoomChatTabs));
      for (final name in names) {
        final label = find.text(name);
        expect(tester.getCenter(label).dy, row.center.dy);
        expect(tester.widget<Text>(label).overflow, TextOverflow.ellipsis);
        expect(tester.widget<Text>(label).maxLines, 1);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text(names.last));
    expect(selected, 2);
    await tester.longPress(find.text(names[1]));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(names[1]), findsNWidgets(2));
    expect(selected, 2);
  });
}
