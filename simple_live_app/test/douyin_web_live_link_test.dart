import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/services/live_room_link_parser.dart';

void main() {
  group('LiveRoomLinkParser Douyin main-site live links', () {
    test('parses /live/<roomId> and /follow/live/<roomId>', () async {
      final parser = LiveRoomLinkParser();

      for (final entry in <String, String>{
        'https://www.douyin.com/live/24680': '24680',
        'https://douyin.com/follow/live/13579': '13579',
      }.entries) {
        final target = await parser.parse(entry.key);
        expect(target?.site.id, Constant.kDouyin, reason: entry.key);
        expect(target?.roomId, entry.value, reason: entry.key);
      }
    });

    test('accepts valid room-id characters and normalizes host case', () async {
      final parser = LiveRoomLinkParser();

      expect(
        (await parser.parse('https://WWW.DOUYIN.COM/live/LM.060313'))?.roomId,
        'LM.060313',
      );
      expect(
        (await parser.parse('https://www.douyin.com/follow/live/room_1-2'))
            ?.roomId,
        'room_1-2',
      );
    });

    test('rejects paths that are not exact live-room routes', () async {
      final parser = LiveRoomLinkParser();

      for (final url in <String>[
        'https://www.douyin.com/',
        'https://www.douyin.com/live',
        'https://www.douyin.com/live/',
        'https://www.douyin.com/live/24680/extra',
        'https://www.douyin.com/foo/live/24680',
        'https://www.douyin.com/follow/live',
        'https://www.douyin.com/follow/live/',
        'https://www.douyin.com/follow/foo/24680',
        'https://www.douyin.com/follow/live/24680/extra',
        'https://www.douyin.com/search/%E7%9B%B4%E6%92%AD',
        'https://www.douyin.com/video/7300000000000000000',
      ]) {
        expect(await parser.parse(url), isNull, reason: url);
      }
    });

    test('rejects lookalike hosts', () async {
      final parser = LiveRoomLinkParser();

      for (final url in <String>[
        'https://www.douyin.com.evil.test/live/24680',
        'https://douyin.com.evil.test/live/24680',
        'https://evil-douyin.com/live/24680',
      ]) {
        expect(await parser.parse(url), isNull, reason: url);
      }
    });
  });
}
