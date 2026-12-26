import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_core/simple_live_core.dart'
    show FollowPin, FollowTagState;

part 'follow_user.g.dart';

enum FollowLiveCheckState { refreshing, fresh, unknown, limited }

@HiveType(typeId: 1)
class FollowUser with FollowPin {
  FollowUser({
    required this.id,
    required this.roomId,
    required this.siteId,
    required this.userName,
    required this.face,
    required this.addTime,
    this.isSpecialFollow = false,
    this.specialFollowOrder = 0,
    this.pinOverride,
    this.tagState,
    this.roomTitle = "",
    this.roomCover = "",
    this.previewUpdatedAt,
    this.xiaohongshuHostId,
  });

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
  @override
  bool isSpecialFollow;

  /// 置顶序列中的顺序，数值越小越靠前。
  @HiveField(10)
  @override
  int specialFollowOrder;

  @HiveField(11)
  @override
  bool? pinOverride;

  @override
  bool get isLiveForPin => liveStatus.value == 2;

  @HiveField(7)
  String roomTitle;

  @HiveField(8)
  String roomCover;

  @HiveField(9)
  DateTime? previewUpdatedAt;

  @HiveField(12)
  Map? tagState;

  @HiveField(13)
  String? xiaohongshuHostId;

  static String? normalizedHostId(Object? value) {
    final id = value?.toString().trim().toLowerCase() ?? '';
    return RegExp(r'^[0-9a-f]{24}$').hasMatch(id) ? id : null;
  }

  FollowTagState get tags => FollowTagState.fromRow({
        'tagState': tagState,
      });
  set tags(FollowTagState value) {
    tagState = value.toJson();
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
      xiaohongshuHostId: siteId == 'xiaohongshu'
          ? normalizedHostId(json['xiaohongshuHostId'])
          : null,
      userName: json['userName']?.toString() ?? "",
      face: json['face']?.toString() ?? "",
      addTime: DateTime.tryParse(json['addTime']?.toString() ?? "") ??
          DateTime.now(),
      isSpecialFollow:
          json["isSpecialFollow"] == true || json["isSpecialFollow"] == 1,
      specialFollowOrder:
          int.tryParse(json["specialFollowOrder"]?.toString() ?? "") ?? 0,
      pinOverride: FollowPin.parseOverride(json['isPinnedFollow']),
      roomTitle: json["roomTitle"]?.toString() ?? "",
      roomCover: json["roomCover"]?.toString() ?? "",
      previewUpdatedAt:
          DateTime.tryParse(json["previewUpdatedAt"]?.toString() ?? ""),
    )..tags = FollowTagState.fromRow(json);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'roomId': roomId,
        'siteId': siteId,
        if (siteId == 'xiaohongshu' && xiaohongshuHostId != null)
          'xiaohongshuHostId': xiaohongshuHostId,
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
      };
}
