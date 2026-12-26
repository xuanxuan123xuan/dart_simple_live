import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/services/xiaohongshu_host_id.dart';
import 'package:simple_live_core/simple_live_core.dart'
    show FollowPin, FollowTagState;

part 'follow_user.g.dart';

enum FollowLiveCheckState { refreshing, fresh, unknown, limited }

@HiveType(typeId: 1)
class FollowUser with FollowPin {
  FollowUser(
      {required this.id,
      required this.roomId,
      required this.siteId,
      required this.userName,
      required this.face,
      required this.addTime,
      this.tag = "全部",
      this.isSpecialFollow = false,
      this.specialFollowOrder = 0,
      this.pinOverride,
      this.tagState,
      this.roomTitle = "",
      this.roomCover = "",
      this.previewUpdatedAt,
      this.xiaohongshuHostId});

  ///id=siteId_roomId
  @HiveField(0)
  @override
  String id;

  @HiveField(1)
  String roomId;

  @HiveField(2)
  String siteId;

  @HiveField(3)
  String userName;

  @HiveField(4)
  String face;

  @HiveField(5)
  @override
  DateTime addTime;

  @HiveField(6)
  String tag;

  @HiveField(7)
  @override
  bool isSpecialFollow;

  /// 置顶序列中的顺序，数值越小越靠前。
  @HiveField(12)
  @override
  int specialFollowOrder;

  @HiveField(13)
  @override
  bool? pinOverride;

  @override
  bool get isLiveForPin => displayLiveStatus == 2;

  @HiveField(8)
  String roomTitle;

  @HiveField(9)
  String roomCover;

  @HiveField(10)
  DateTime? previewUpdatedAt;

  @HiveField(11)
  String? xiaohongshuHostId;

  @HiveField(14)
  Map? tagState;

  FollowTagState get tags =>
      FollowTagState.fromRow({'tagState': tagState, 'tag': tag});
  set tags(FollowTagState value) {
    tagState = value.toJson();
    tag = value.names.firstOrNull ?? '全部';
  }

  List<String> get tagNames => tags.names;

  bool includeLegacyTag(String name) {
    name = name.trim();
    final state = tags;
    if (state.names.contains(name)) return false;
    state.merge(FollowTagState.fromRow({'tag': name}));
    if (!state.names.contains(name)) return false;
    tags = state;
    return true;
  }

  /// 直播状态
  /// 0=未知(加载中) 1=未开播 2=直播中
  Rx<int> liveStatus = 0.obs;

  /// 本次网络核验状态，仅存在于运行时，不持久化。
  Rx<FollowLiveCheckState> liveCheckState = FollowLiveCheckState.unknown.obs;

  // Retain the last confirmed status for start notifications, but never show
  // it as current after a failed host/room check.
  int get displayLiveStatus =>
      siteId == Constant.kXiaohongshu &&
              liveCheckState.value == FollowLiveCheckState.unknown
          ? 0
          : liveStatus.value;

  /// 开播时间戳
  String? liveStartTime;

  factory FollowUser.fromJson(Map<String, dynamic> json) {
    final roomId = json['roomId']?.toString().trim() ?? "";
    final siteId = json['siteId']?.toString().trim() ?? "";
    final id = (json['id']?.toString().trim().isNotEmpty ?? false)
        ? json['id'].toString().trim()
        : "${siteId}_$roomId";
    final tagValue = json["tag"]?.toString().trim();
    return FollowUser(
      id: id,
      roomId: roomId,
      siteId: siteId,
      userName: json['userName']?.toString() ?? "",
      face: json['face']?.toString() ?? "",
      addTime: DateTime.tryParse(json['addTime']?.toString() ?? "") ??
          DateTime.now(),
      tag: tagValue?.isNotEmpty == true ? tagValue! : "全部",
      isSpecialFollow:
          json["isSpecialFollow"] == true || json["isSpecialFollow"] == 1,
      specialFollowOrder:
          int.tryParse(json["specialFollowOrder"]?.toString() ?? "") ?? 0,
      pinOverride: FollowPin.parseOverride(json['isPinnedFollow']),
      roomTitle: json["roomTitle"]?.toString() ?? "",
      roomCover: json["roomCover"]?.toString() ?? "",
      previewUpdatedAt:
          DateTime.tryParse(json["previewUpdatedAt"]?.toString() ?? ""),
      xiaohongshuHostId: normalizeXiaohongshuHostId(
        json["xiaohongshuHostId"],
      ),
    )..tags = FollowTagState.fromRow(json);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'roomId': roomId,
        'siteId': siteId,
        'userName': userName,
        'face': face,
        'addTime': addTime.toString(),
        'tag': tagNames.firstOrNull ?? '全部',
        'tagNames': tagNames,
        'tagState': tags.toJson(),
        'isSpecialFollow': isSpecialFollow,
        'specialFollowOrder': specialFollowOrder,
        if (pinOverride != null) 'isPinnedFollow': pinOverride,
        'roomTitle': roomTitle,
        'roomCover': roomCover,
        'previewUpdatedAt': previewUpdatedAt?.toIso8601String() ?? "",
        if (normalizeXiaohongshuHostId(xiaohongshuHostId) case final hostId?)
          'xiaohongshuHostId': hostId,
      };
}
