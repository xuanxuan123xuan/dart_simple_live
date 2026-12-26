import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/services/live_room_link_parser.dart';

void main() {
  final site = Sites.allSites[Constant.kXiaohongshu]!;
  const room = '570493541297105186';
  const host = '5eafa4cc0000000001005613';
  const link = 'https://www.xiaohongshu.com/livestream/$room?host_id=$host';

  test('single-site search opens a live link in both modes and keeps its host',
      () async {
    final opened = <LiveRoomLinkTarget>[];
    final controller = SearchListController(site, onOpenLink: opened.add);
    addTearDown(controller.onClose);
    for (final mode in [0, 1]) {
      await controller.search(query: '进入直播 $link，', mode: mode);
      expect(opened.last.roomId, room);
      expect(opened.last.xiaohongshuHostId, host);
    }
    expect(opened, hasLength(2));
    await controller.search(query: 'https://www.xiaohongshu.com/explore/123');
    expect(controller.pageError.value, isTrue);
    expect(opened, hasLength(2));
  });

  test('a late short link cannot replace a newer keyword', () async {
    final redirect = Completer<String>();
    final controller = SearchListController(
      site,
      linkParser: LiveRoomLinkParser(locationResolver: (_) => redirect.future),
      onOpenLink: (_) => fail('stale navigation'),
    );
    addTearDown(controller.onClose);
    final stale = controller.search(query: 'https://xhslink.com/a/abc');
    await controller.search(query: '主播', mode: 1);
    redirect.complete(link);
    await stale;
    expect(controller.keyword, '主播');
    expect(controller.pageLoadding.value, isFalse);
    expect(controller.pageError.value, isFalse);
  });
}
