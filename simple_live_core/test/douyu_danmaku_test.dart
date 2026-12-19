import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void main() {
  test('Douyu error responses do not confirm the room connection', () {
    final danmaku = DouyuDanmaku();
    final frame = danmaku.serializeDouyu('type@=err/code@=1/');

    expect(danmaku.decodeMessage(frame), isFalse);
  });

  test('Douyu business responses confirm the room connection', () {
    final danmaku = DouyuDanmaku();
    final messages = <LiveMessage>[];
    danmaku.onMessage = messages.add;

    expect(
      danmaku.decodeMessage(danmaku.serializeDouyu('type@=uenter/')),
      isTrue,
    );
    expect(
      danmaku.decodeMessage(danmaku.serializeDouyu('type@=dgb/gfid@=1/')),
      isTrue,
    );
    expect(
      danmaku.decodeMessage(danmaku.serializeDouyu(
        'type@=chatmsg/dms@=1/nn@=tester/txt@=hello/',
      )),
      isTrue,
    );
    expect(messages, hasLength(1));
    expect(messages.single.message, 'hello');
  });
}
