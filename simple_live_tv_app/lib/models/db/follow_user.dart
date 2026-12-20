import 'package:get/get.dart';
import 'package:hive/hive.dart';

part 'follow_user.g.dart';

enum FollowLiveCheckState { refreshing, fresh, unknown, limited }

@HiveType(typeId: 1)
class FollowUser {
  FollowUser({
    required this.id,
    required this.roomId,
    required this.siteId,
    required this.userName,
    required this.face,
    required this.addTime,
    this.isSpecialFollow = false,
    this.specialFollowOrder = 0,
    this.roomTitle = "",
    this.roomCover = "",
    this.previewUpdatedAt,
  });

  ///id=siteId_roomId
  @HiveField(0)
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
  DateTime addTime;

  @HiveField(6)
  bool isSpecialFollow;

  /// 特别关注置顶序列中的顺序，数值越小越靠前。
  @HiveField(10)
  int specialFollowOrder;

  @HiveField(7)
  String roomTitle;

  @HiveField(8)
  String roomCover;

  @HiveField(9)
  DateTime? previewUpdatedAt;

  /// 直播状态
  /// 0=未知(加载中) 1=未开播 2=直播中
  Rx<int> liveStatus = 0.obs;

  /// 本次网络核验状态，仅存在于运行时，不持久化。
  Rx<FollowLiveCheckState> liveCheckState = FollowLiveCheckState.unknown.obs;

  factory FollowUser.fromJson(Map<String, dynamic> json) {
    final roomId = json['roomId']?.toString().trim() ?? "";
    final siteId = json['siteId']?.toString().trim() ?? "";
    final id = (json['id']?.toString().trim().isNotEmpty ?? false)
        ? json['id'].toString().trim()
        : "${siteId}_$roomId";
    return FollowUser(
      id: id,
      roomId: roomId,
      siteId: siteId,
      userName: json['userName']?.toString() ?? "",
      face: json['face']?.toString() ?? "",
      addTime: DateTime.tryParse(json['addTime']?.toString() ?? "") ??
          DateTime.now(),
      isSpecialFollow:
          json["isSpecialFollow"] == true || json["isSpecialFollow"] == 1,
      specialFollowOrder:
          int.tryParse(json["specialFollowOrder"]?.toString() ?? "") ?? 0,
      roomTitle: json["roomTitle"]?.toString() ?? "",
      roomCover: json["roomCover"]?.toString() ?? "",
      previewUpdatedAt:
          DateTime.tryParse(json["previewUpdatedAt"]?.toString() ?? ""),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'roomId': roomId,
        'siteId': siteId,
        'userName': userName,
        'face': face,
        'addTime': addTime.toString(),
        'isSpecialFollow': isSpecialFollow,
        'specialFollowOrder': specialFollowOrder,
        'roomTitle': roomTitle,
        'roomCover': roomCover,
        'previewUpdatedAt': previewUpdatedAt?.toIso8601String() ?? "",
      };
}
