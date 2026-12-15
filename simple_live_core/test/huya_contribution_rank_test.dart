import 'package:simple_live_core/src/model/tars/huya_rank.dart';
import 'package:tars_dart/tars/codec/tars_input_stream.dart';
import 'package:test/test.dart';

void main() {
  test('request carries a presenter UID larger than 32 bits', () {
    final bytes =
        HuyaRankRequest(1099531752746, HuyaRankType.interaction).toByteArray();
    final request = HuyaRankRequest(0, HuyaRankType.interaction)
      ..readFrom(TarsInputStream(bytes));
    expect(request.presenterId, 1099531752746);
  });

  test('guest week rank decodes distinct entries and scales public scores', () {
    final response = HuyaRankResponse(HuyaRankType.interaction);
    response.list
      ..scale = 100
      ..showScoreMode = '1'
      ..entries = [
        HuyaRankEntry(HuyaRankType.interaction)
          ..nickname = '观众甲'
          ..avatar = 'https://example.org/avatar.jpg'
          ..rank = 1
          ..level = 31
          ..score = 7900,
        HuyaRankEntry(HuyaRankType.interaction)
          ..nickname = '观众乙'
          ..rank = 2
          ..legacyScore = 6750,
      ];
    final decoded = HuyaRankResponse(HuyaRankType.interaction)
      ..readFrom(TarsInputStream(response.toByteArray()));
    final list = decoded.list;
    expect(list.entries.map((e) => e.rank), [1, 2]);
    expect(list.entries.first.nickname, '观众甲');
    expect(list.entries.first.avatar, 'https://example.org/avatar.jpg');
    expect(list.entries.first.level, 31);
    expect(list.entries.map(list.scoreText), ['79', '67.5']);
  });

  for (final type in HuyaRankType.values) {
    test('$type has no placeholder entries when empty', () {
      final response = HuyaRankResponse(type);
      final decoded = HuyaRankResponse(type)
        ..readFrom(TarsInputStream(response.toByteArray()));
      expect(decoded.list.entries, isEmpty);
    });
  }

  for (final type in [
    HuyaRankType.fans,
    HuyaRankType.superFans,
    HuyaRankType.guardian,
    HuyaRankType.vip
  ]) {
    test('$type preserves the correct metric', () {
      final response = HuyaRankResponse(type);
      response.list
        ..badgeName = '徽章'
        ..entries = [
          HuyaRankEntry(type)
            ..nickname = '观众'
            ..badgeLevel = 8
            ..score = 72
        ];
      final decoded = HuyaRankResponse(type)
        ..readFrom(TarsInputStream(response.toByteArray()));
      final item = decoded.list.entries.single;
      expect(item.nickname, '观众');
      if (type == HuyaRankType.vip) {
        expect(decoded.list.scoreText(item), isEmpty);
      } else if (type == HuyaRankType.guardian) {
        expect(decoded.list.scoreText(item), '72 天');
      } else {
        expect(decoded.list.scoreText(item), '72');
        expect(item.badgeLevel, 8);
        expect(decoded.list.badgeName, '徽章');
      }
    });
  }

  test('guest hides restricted scores and does not invent zeroes', () {
    final entry = HuyaRankEntry(HuyaRankType.interaction)..score = 500;
    final list = HuyaRankList(HuyaRankType.interaction);
    for (final mode in ['', '0', '2']) {
      list.showScoreMode = mode;
      expect(list.scoreText(entry), isEmpty);
    }
    list.showScoreMode = '1';
    expect(list.scoreText(HuyaRankEntry(HuyaRankType.interaction)), isEmpty);
    list.scale = -10;
    expect(list.scoreText(entry), '5000');
    list.scale = 0;
    expect(list.scoreText(entry), '500');
  });
}
