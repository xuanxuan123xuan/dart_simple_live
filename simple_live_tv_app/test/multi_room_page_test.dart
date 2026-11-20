import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_tv_app/modules/multi_room/multi_room_player_controller.dart';

const _emojiUrl = 'asset://assets/images/douyin_emoji/weixiao.png';

/// 手动驱动的帧调度器，避免测试依赖真实帧。
class _ManualFrames {
  final List<void Function()> _callbacks = [];

  void schedule(void Function() callback) {
    _callbacks.add(callback);
  }

  void runFrame() {
    final pending = List<void Function()>.of(_callbacks);
    _callbacks.clear();
    for (final callback in pending) {
      callback();
    }
  }
}

/// 记录画布最终收到的弹幕内容。
class _RecordingDanmaku {
  final items = <DanmakuContentItem>[];
  int clearCount = 0;

  late final DanmakuController controller = DanmakuController(
    onAddDanmaku: items.add,
    onUpdateOption: (_) {},
    onPause: () {},
    onResume: () {},
    onClear: () => clearCount += 1,
  );
}

MultiRoomItem _roomItem() {
  return MultiRoomItem(
    site: Site(
      id: 'bilibili',
      name: '哔哩哔哩',
      logo: '',
      liveSite: BiliBiliSite(),
      index: 0,
    ),
    roomId: '1000',
    userName: 'tester',
    face: '',
  );
}

LiveMessage _message({
  List<LiveMessageSpan>? spans,
  List<String>? imageUrls,
  String text = '前[微笑]后',
}) {
  return LiveMessage(
    type: LiveMessageType.chat,
    userName: 'tester',
    message: text,
    color: LiveMessageColor(10, 20, 30),
    imageUrls: imageUrls,
    spans: spans,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MultiRoomPlayerController danmaku', () {
    test('keeps emoji parts from spans on the multi-room canvas', () {
      final recorder = _RecordingDanmaku();
      final controller = MultiRoomPlayerController(_roomItem());
      controller.liveStatus.value = true;
      controller.initDanmakuController(recorder.controller);

      controller.handleDanmakuMessage(
        _message(
          spans: const [
            LiveMessageSpan.text('前'),
            LiveMessageSpan.image(_emojiUrl, fallbackText: '[微笑]'),
            LiveMessageSpan.text('后'),
          ],
          imageUrls: const [_emojiUrl],
        ),
        renderEmoji: true,
        smooth: false,
      );

      expect(recorder.items, hasLength(1));
      final content = recorder.items.single;
      expect(content.text, '前[微笑]后');
      expect(content.parts, hasLength(3));
      expect(content.parts![1].imageUrl, _emojiUrl);
      expect(content.parts![1].fallbackText, '[微笑]');
      expect(content.parts![2].text, '后');
    });

    test('falls back to imageUrls when the message has no spans', () {
      final recorder = _RecordingDanmaku();
      final controller = MultiRoomPlayerController(_roomItem());
      controller.liveStatus.value = true;
      controller.initDanmakuController(recorder.controller);

      controller.handleDanmakuMessage(
        _message(imageUrls: const [_emojiUrl]),
        renderEmoji: true,
        smooth: false,
      );

      expect(recorder.items, hasLength(1));
      expect(recorder.items.single.parts, isNull);
      expect(recorder.items.single.imageUrls, const [_emojiUrl]);
    });

    test('smooth mode renders the backlog frame by frame', () {
      final frames = _ManualFrames();
      final recorder = _RecordingDanmaku();
      final controller = MultiRoomPlayerController(
        _roomItem(),
        danmakuFrameScheduler: frames.schedule,
      );
      controller.liveStatus.value = true;
      controller.initDanmakuController(recorder.controller);

      controller.handleDanmakuMessage(
        _message(text: '第一条'),
        renderEmoji: true,
        smooth: true,
      );
      controller.handleDanmakuMessage(
        _message(text: '第二条'),
        renderEmoji: true,
        smooth: true,
      );

      expect(recorder.items, isEmpty);

      frames.runFrame();

      expect(recorder.items, hasLength(2));
      expect(recorder.items.first.text, '第一条');
      expect(recorder.items.last.text, '第二条');
    });

    test('real time mode renders immediately', () {
      final frames = _ManualFrames();
      final recorder = _RecordingDanmaku();
      final controller = MultiRoomPlayerController(
        _roomItem(),
        danmakuFrameScheduler: frames.schedule,
      );
      controller.liveStatus.value = true;
      controller.initDanmakuController(recorder.controller);

      controller.handleDanmakuMessage(
        _message(text: '实时'),
        renderEmoji: true,
        smooth: false,
      );

      expect(recorder.items, hasLength(1));
      expect(recorder.items.single.text, '实时');
    });

    test('stopping the room drops the pending queue and clears the canvas',
        () async {
      final frames = _ManualFrames();
      final recorder = _RecordingDanmaku();
      final controller = MultiRoomPlayerController(
        _roomItem(),
        danmakuFrameScheduler: frames.schedule,
      );
      controller.liveStatus.value = true;
      controller.initDanmakuController(recorder.controller);

      controller.handleDanmakuMessage(
        _message(text: '停止前'),
        renderEmoji: true,
        smooth: true,
      );
      await controller.stopDanmaku();
      frames.runFrame();

      expect(recorder.items, isEmpty);
      expect(recorder.clearCount, 1);

      // 旧代次的消息不会再进入新画布。
      controller.handleDanmakuMessage(
        _message(text: '旧连接'),
        renderEmoji: true,
        smooth: false,
        generation: 0,
      );
      expect(recorder.items, isEmpty);
    });
  });
}
