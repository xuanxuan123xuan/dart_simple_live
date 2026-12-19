import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void main() {
  test('decodes all chat packets after a control packet, in byte order', () {
    final danmaku = DouyuDanmaku();
    final messages = <LiveMessage>[];
    danmaku.onMessage = messages.add;
    final batch = [
      ...danmaku.serializeDouyu('type@=loginres/'),
      for (final text in ['你好', 'second'])
        ...danmaku
            .serializeDouyu('type@=chatmsg/dms@=1/nn@=tester/txt@=$text/'),
    ];
    expect(danmaku.decodeMessage(batch), isTrue);
    expect(messages.map((msg) => msg.message), ['你好', 'second']);
  });

  test('truncated trailing packet does not discard a complete packet', () {
    final danmaku = DouyuDanmaku();
    final first = danmaku.serializeDouyu('type@=uenter/');
    final partial = first.sublist(0, first.length - 1);
    expect(danmaku.decodeMessage(partial), isFalse);
    expect(danmaku.decodeMessage([...first, ...partial]), isTrue);
  });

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
