import 'dart:convert';

enum LiveStatusState {
  live,
  offline,
  unknown,
}

class LiveRoomDetail {
  /// 房间ID
  final String roomId;

  /// 房间标题
  final String title;

  /// 标题由昵称或分区名代替时，不应覆盖关注页缓存的实际标题。
  final bool titleIsFallback;

  /// 封面
  final String cover;

  /// 用户名
  final String userName;

  /// 头像
  final String userAvatar;

  /// 在线
  final int online;

  /// 介绍
  final String? introduction;

  /// 公告
  final String? notice;

  /// 状态
  final bool status;

  /// 可区分请求失败/响应不完整和明确下播的直播状态。
  final LiveStatusState? liveStatusState;

  LiveStatusState get resolvedLiveStatus =>
      liveStatusState ??
      (status || isRecord ? LiveStatusState.live : LiveStatusState.offline);

  /// 附加信息
  final dynamic data;

  /// 弹幕附加信息
  final dynamic danmakuData;

  /// 是否录播
  final bool isRecord;

  /// 链接
  final String url;

  /// 显示时间
  final String? showTime;

  /// 当前直播间所属分区 ID
  final String? categoryId;

  /// 当前直播间所属分区名称
  final String? categoryName;

  /// 当前直播间所属父分区 ID
  final String? categoryParentId;

  /// 当前直播间所属父分区名称
  final String? categoryParentName;

  /// 当前直播间所属分区图标
  final String? categoryPic;

  LiveRoomDetail({
    required this.roomId,
    required this.title,
    this.titleIsFallback = false,
    required this.cover,
    required this.userName,
    required this.userAvatar,
    required this.online,
    this.introduction,
    this.notice,
    required this.status,
    this.data,
    this.liveStatusState,
    this.danmakuData,
    required this.url,
    this.isRecord = false,
    this.showTime,
    this.categoryId,
    this.categoryName,
    this.categoryParentId,
    this.categoryParentName,
    this.categoryPic,
  });

  @override
  String toString() {
    return json.encode({
      "roomId": roomId,
      "title": title,
      "cover": cover,
      "userName": userName,
      "userAvatar": userAvatar,
      "online": online,
      "introduction": introduction,
      "notice": notice,
      "status": status,
      "data": data.toString(),
      "liveStatusState": liveStatusState?.name,
      "danmakuData": danmakuData.toString(),
      "url": url,
      "isRecord": isRecord,
      "showTime": showTime,
      "categoryId": categoryId,
      "categoryName": categoryName,
      "categoryParentId": categoryParentId,
      "categoryParentName": categoryParentName,
      "categoryPic": categoryPic,
    });
  }
}
