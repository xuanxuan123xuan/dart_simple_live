import 'package:tars_dart/tars/codec/tars_input_stream.dart';
import 'package:tars_dart/tars/codec/tars_output_stream.dart';
import 'package:tars_dart/tars/codec/tars_struct.dart';

import 'huya_user_id.dart';

enum HuyaRankType {
  interaction('getWeekRankPanel'),
  fans('getFansScoreRankPanel'),
  superFans('getSuperFansRankPanel'),
  guardian('getGuardianScoreRankPanel2'),
  vip('getVipBarList');

  const HuyaRankType(this.method);
  final String method;
}

class HuyaRankRequest extends TarsStruct {
  HuyaRankRequest(this.presenterId, this.type);

  int presenterId;
  final HuyaRankType type;
  int get _pidTag => type == HuyaRankType.vip ? 5 : 1;

  @override
  void writeTo(TarsOutputStream output) {
    output.write(HuyaUserId(), 0);
    output.write(presenterId, _pidTag);
    if (type == HuyaRankType.guardian) {
      output.write(0, 2);
      output.write(50, 3);
    }
  }

  @override
  void readFrom(TarsInputStream input) {
    presenterId = input.readInt(_pidTag, true);
  }

  @override
  HuyaRankRequest deepCopy() => HuyaRankRequest(presenterId, type);

  @override
  void displayAsString(StringBuffer sb, int level) => sb.write(presenterId);
}

class HuyaRankResponse extends TarsStruct {
  HuyaRankResponse(this.type) : list = HuyaRankList(type);
  final HuyaRankType type;
  HuyaRankList list;

  @override
  void readFrom(TarsInputStream input) {
    if (type == HuyaRankType.interaction) {
      list = input.read(HuyaRankList(type), 0, true);
    } else {
      list.readFrom(input);
    }
  }

  @override
  void writeTo(TarsOutputStream output) {
    if (type == HuyaRankType.interaction) {
      output.write(list, 0);
    } else {
      list.writeTo(output);
    }
  }

  @override
  HuyaRankResponse deepCopy() => HuyaRankResponse(type)..list = list.deepCopy();

  @override
  void displayAsString(StringBuffer sb, int level) =>
      list.displayAsString(sb, level);
}

class HuyaRankList extends TarsStruct {
  HuyaRankList(this.type);
  final HuyaRankType type;
  List<HuyaRankEntry> entries = [];
  String badgeName = "";
  int get _itemsTag => type == HuyaRankType.vip ? 4 : 0;
  String showScoreMode = "";
  int scale = 1;

  @override
  void readFrom(TarsInputStream input) {
    entries =
        input.readList<HuyaRankEntry>([HuyaRankEntry(type)], _itemsTag, false);
    if (type == HuyaRankType.interaction) {
      final flags = input.read({"": ""}, 5, false) as Map;
      showScoreMode = flags["showScoreMode"] ?? "";
      scale = input.readInt(6, false);
    } else if (type == HuyaRankType.fans || type == HuyaRankType.superFans) {
      badgeName = input.readString(type == HuyaRankType.fans ? 1 : 7, false);
    }
  }

  @override
  void writeTo(TarsOutputStream output) {
    output.write(entries, _itemsTag);
    if (type == HuyaRankType.interaction) {
      output.write({"showScoreMode": showScoreMode}, 5);
      output.write(scale, 6);
    } else if (type == HuyaRankType.fans || type == HuyaRankType.superFans) {
      output.write(badgeName, type == HuyaRankType.fans ? 1 : 7);
    }
  }

  // 游客只展示公开模式的分数，其他模式仍保留榜单次序。
  String scoreText(HuyaRankEntry entry) {
    if (type == HuyaRankType.vip) return "";
    if (type == HuyaRankType.guardian) return "${entry.score} 天";
    if (type != HuyaRankType.interaction) return entry.score.toString();
    if (showScoreMode != "1") return "";
    final score = entry.score > 0 ? entry.score : entry.legacyScore;
    if (score <= 0) return "";
    if (scale < 0) return (score * -scale).toString();
    if (scale <= 1) return score.toString();
    if (score % scale == 0) return (score ~/ scale).toString();
    return (score / scale).toString();
  }

  @override
  HuyaRankList deepCopy() => HuyaRankList(type)
    ..badgeName = badgeName
    ..entries = entries.map((item) => item.deepCopy()).toList()
    ..showScoreMode = showScoreMode
    ..scale = scale;

  @override
  void displayAsString(StringBuffer sb, int level) => sb.write(entries.length);
}

class HuyaRankEntry extends TarsStruct {
  HuyaRankEntry(this.type);
  final HuyaRankType type;
  int badgeLevel = 0;
  String nickname = "";
  String avatar = "";
  int level = 0;
  int rank = 0;
  int score = 0;
  int legacyScore = 0;

  @override
  void readFrom(TarsInputStream input) {
    nickname = input.readString(type == HuyaRankType.vip ? 5 : 1, false);
    switch (type) {
      case HuyaRankType.interaction:
        legacyScore = input.readInt(2, false);
        avatar = input.readString(5, false);
        level = input.readInt(6, false);
        rank = input.readInt(7, false);
        score = input.readInt(8, false);
      case HuyaRankType.fans:
        avatar = input.readString(2, false);
        score = input.readInt(3, false);
        badgeLevel = input.readInt(4, false);
        level = input.readInt(6, false);
      case HuyaRankType.superFans:
        avatar = input.readString(2, false);
        level = input.readInt(3, false);
        rank = input.readInt(4, false);
        score = input.readInt(5, false);
        badgeLevel = input.readInt(8, false);
      case HuyaRankType.guardian:
        avatar = input.readString(2, false);
        rank = input.readInt(4, false);
        score = input.readInt(12, false); // iAccompanyDay
      case HuyaRankType.vip:
        avatar = input.readString(8, false);
        level = input.readInt(10, false);
    }
  }

  @override
  void writeTo(TarsOutputStream output) {
    output.write(nickname, type == HuyaRankType.vip ? 5 : 1);
    switch (type) {
      case HuyaRankType.interaction:
        output.write(legacyScore, 2);
        output.write(avatar, 5);
        output.write(level, 6);
        output.write(rank, 7);
        output.write(score, 8);
      case HuyaRankType.fans:
        output.write(avatar, 2);
        output.write(score, 3);
        output.write(badgeLevel, 4);
        output.write(level, 6);
      case HuyaRankType.superFans:
        output.write(avatar, 2);
        output.write(level, 3);
        output.write(rank, 4);
        output.write(score, 5);
        output.write(badgeLevel, 8);
      case HuyaRankType.guardian:
        output.write(avatar, 2);
        output.write(rank, 4);
        output.write(score, 12);
      case HuyaRankType.vip:
        output.write(avatar, 8);
        output.write(level, 10);
    }
  }

  @override
  HuyaRankEntry deepCopy() => HuyaRankEntry(type)
    ..badgeLevel = badgeLevel
    ..nickname = nickname
    ..legacyScore = legacyScore
    ..avatar = avatar
    ..level = level
    ..rank = rank
    ..score = score;

  @override
  void displayAsString(StringBuffer sb, int level) => sb.write(rank);
}
