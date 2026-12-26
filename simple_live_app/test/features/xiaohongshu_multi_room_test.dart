import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_player_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';

MultiRoomPlayerController _tile(String id, XiaohongshuInteractionFetcher fetch,
    {LiveStatusState status = LiveStatusState.live}) {
  final item = MultiRoomItem(
    site: Sites.allSites[Constant.kXiaohongshu]!,
    roomId: id,
    userName: '主播',
    face: '',
  );
  return MultiRoomPlayerController(item)
    ..liveStatus.value = status == LiveStatusState.live
    ..detail.value = LiveRoomDetail(
      roomId: id,
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: status == LiveStatusState.live,
      liveStatusState: status,
      url: '',
      danmakuData: XiaohongshuDanmakuArgs(
        roomId: id,
        fetchPage: fetch,
        retryDelay: Duration.zero,
      ),
    );
}

XiaohongshuInteractionPage _page(int count) => XiaohongshuInteractionPage(
    comments: const [], viewerCount: count, praiseCount: 0);

void main() {
  testWidgets('receiver exhaustion waits for manual retry of just that tile',
      (tester) async {
    var attempts = 0;
    final first = _tile('1234', (cursor) async {
      attempts++;
      if (attempts <= 3) throw CoreError('断网', kind: CoreErrorKind.network);
      return _page(25);
    });
    await first.restoreDanmaku();
    expect(attempts, 3);
    expect(first.danmakuError.value, isNotEmpty);
    expect(first.errorText.value, isEmpty);
    expect(first.streamStatus.value, isEmpty);
    expect(first.liveStatus.value, isTrue);
    await tester.pump(const Duration(seconds: 40));
    expect(attempts, 3);
    var count = 90;
    final second = _tile('5678', (_) async => _page(count++));
    await second.restoreDanmaku();
    await Future.wait([first.reconnectDanmaku(), first.reconnectDanmaku()]);
    expect(first.danmakuError.value, isEmpty);
    expect(first.viewerCount.value, 25);
    expect(attempts, 4);
    await first.degradeDanmaku();
    await tester.pump(const Duration(seconds: 6));
    expect(attempts, 4);
    expect(second.viewerCount.value, 91);
    await second.degradeDanmaku();
  });

  test('unknown status does not show offline or subscribe', () async {
    final tile = _tile('1234', (_) async => fail('unexpected subscription'),
        status: LiveStatusState.unknown);
    expect(tile.statusUnconfirmed, isTrue);
    await tile.restoreDanmaku();
    expect(tile.danmakuError.value, isEmpty);
  });
}
