import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_app/routes/account_route_target.dart';
import 'package:simple_live_app/routes/ios_pip_room_route.dart';
import 'package:simple_live_app/routes/kuaishou_login_recommendation.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/kuaishou_account_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

typedef RoomSelectionCallback = void Function(Site site, String roomId);

/// APP页面跳转封装
/// * 需要参数的页面都应使用此类
/// * 如不需要参数，可以使用Get.toNamed
class AppNavigator {
  static final Map<String, DateTime> _lastLiveRoomOpenAt = {};
  static bool _kuaishouLoginRecommendationShowing = false;
  static int _categoryDetailSequence = 0;

  /// Return to the root page before selecting a main navigation destination.
  ///
  /// Main destinations are the app shell, so opening one from a detail route
  /// must not leave the detail route (or a live-room route) underneath it.
  static void toIndexedDestination(int index) {
    Get.offAllNamed(
      RoutePath.kIndex,
      arguments: <String, dynamic>{"initialIndex": index},
    );
  }

  /// 跳转至观看记录
  static Future<dynamic> toHistory({
    RoomSelectionCallback? onRoomSelected,
  }) {
    return Get.toNamed(
          RoutePath.kHistory,
          arguments: onRoomSelected == null
              ? null
              : {
                  "onRoomSelected": onRoomSelected,
                },
        ) ??
        Future.value();
  }

  /// 跳转至分类详情
  static void toCategoryDetail(
      {required Site site,
      required LiveSubCategory category,
      RoomSelectionCallback? onRoomSelected,
      String? excludedRoomId}) {
    final controllerTag =
        "${site.id}:${category.id}:${++_categoryDetailSequence}";
    // A child category replaces the current detail route. Keeping every
    // drill-down as a push leaves an unbounded stack of identical routes and
    // makes the back gesture traverse stale category pages.
    final navigate = Get.currentRoute == RoutePath.kCategoryDetail
        ? Get.offNamed
        : Get.toNamed;
    navigate(
      RoutePath.kCategoryDetail,
      arguments: {
        "site": site,
        "category": category,
        "controllerTag": controllerTag,
        if (onRoomSelected != null) "onRoomSelected": onRoomSelected,
        if (excludedRoomId != null) "excludedRoomId": excludedRoomId,
      },
      preventDuplicates: false,
    );
  }

  /// 跳转至直播间
  static Future<dynamic> toLiveRoomDetail({
    required Site site,
    required String roomId,
    String? douyinSecUserId,
    String? xiaohongshuHostId,
    bool initialDesktopSidePanelCollapsed = false,
    bool replace = false,
  }) async {
    if (Platform.isIOS && IosPipRoomRoute.isDetachedRoom(site.id, roomId)) {
      return IosPipRoomRoute.openDetached(replace: replace);
    }
    final roomKey = "${site.id}_$roomId";
    final lastOpenAt = _lastLiveRoomOpenAt[roomKey];
    final now = DateTime.now();
    if (lastOpenAt != null &&
        now.difference(lastOpenAt) < const Duration(milliseconds: 1500)) {
      SmartDialog.showToast("正在打开直播间，请稍候");
      return Future.value();
    }
    _lastLiveRoomOpenAt[roomKey] = now;

    if (site.id == Constant.kBiliBili &&
        !BiliBiliAccountService.instance.logined.value &&
        AppSettingsController.instance.bilibiliLoginTip.value) {
      var result = await Utils.showAlertDialog(
        "哔哩哔哩需要登录才能观看高清直播，是否前往登录？",
        title: "登录哔哩哔哩",
        actions: [
          TextButton(
            onPressed: () {
              AppSettingsController.instance.setBiliBiliLoginTip(false);
              Get.back(result: false);
            },
            child: const Text("不再提示"),
          ),
        ],
      );
      if (result == true) {
        await toBiliBiliLogin();
        if (!BiliBiliAccountService.instance.logined.value) {
          SmartDialog.showToast("未完成登录");
        }
      }
    }

    await _showKuaishouLoginRecommendationBeforeEntry(site);

    final arguments = {
      "site": site,
      "initialDesktopSidePanelCollapsed": initialDesktopSidePanelCollapsed,
      if (site.id == Constant.kDouyin &&
          (douyinSecUserId?.trim().isNotEmpty ?? false))
        "douyinSecUserId": douyinSecUserId!.trim(),
      if (site.id == Constant.kXiaohongshu &&
          (xiaohongshuHostId?.trim().isNotEmpty ?? false))
        "xiaohongshuHostId": xiaohongshuHostId!.trim(),
    };
    final parameters = {"roomId": roomId};
    return (replace
            ? Get.offNamed(
                RoutePath.kLiveRoomDetail,
                arguments: arguments,
                parameters: parameters,
              )
            : Get.toNamed(
                RoutePath.kLiveRoomDetail,
                arguments: arguments,
                parameters: parameters,
              )) ??
        Future.value();
  }

  static Future<void> _showKuaishouLoginRecommendationBeforeEntry(
    Site site,
  ) async {
    if (_kuaishouLoginRecommendationShowing ||
        !Get.isRegistered<KuaishouAccountService>() ||
        !Get.isRegistered<LocalStorageService>()) {
      return;
    }
    final storage = LocalStorageService.instance;
    final shouldShow = KuaishouLoginRecommendation.shouldShow(
      isKuaishou: site.id == Constant.kKuaishou,
      isAnonymous: KuaishouAccountService.instance.activeSession == null,
      hasBeenShown: storage.getValue(
        LocalStorageService.kKuaishouAnonymousLoginRecommendationShown,
        false,
      ),
    );
    if (!shouldShow) {
      return;
    }

    _kuaishouLoginRecommendationShowing = true;
    try {
      await storage.setValue(
        LocalStorageService.kKuaishouAnonymousLoginRecommendationShown,
        true,
      );
      final goToLogin = await Utils.showAlertDialog(
        KuaishouLoginRecommendation.message,
        title: KuaishouLoginRecommendation.title,
        confirm: "去登录",
        cancel: "继续观看",
      );
      if (goToLogin) {
        await Get.toNamed(RoutePath.kKuaishouAccount);
      }
    } finally {
      _kuaishouLoginRecommendationShowing = false;
    }
  }

  static Future<dynamic> toMultiRoom(
    List<MultiRoomItem> rooms, {
    bool returnToLiveRoom = false,
  }) {
    final unavailableReason = PlatformUtils.inlineMultiRoomUnavailableReason;
    if (unavailableReason != null) {
      SmartDialog.showToast(unavailableReason);
      return Future.value();
    }
    if (PlatformUtils.isMobileApp &&
        rooms.length > PlatformUtils.mobileMultiRoomMax) {
      SmartDialog.showToast("移动端最多支持4个直播间");
      return Future.value();
    }
    return Get.toNamed(
          RoutePath.kMultiRoom,
          arguments: MultiRoomLaunchArgs(
            rooms: rooms,
            returnToLiveRoom: returnToLiveRoom,
          ),
        ) ??
        Future.value();
  }

  /// 跳转至哔哩哔哩登录
  static Future toBiliBiliLogin() async {
    if (Platform.isAndroid || Platform.isIOS) {
      await Get.toNamed(RoutePath.kBiliBiliWebLogin);
    } else {
      await Get.toNamed(RoutePath.kBiliBiliQRLogin);
    }
  }

  /// 打开账号管理，并在页面就绪后直接展示抖音 Cookie 配置。
  static Future<dynamic> toDouyinCookieConfig() {
    return Get.toNamed(
          RoutePath.kSettingsAccount,
          arguments: AccountRouteTarget.douyinCookieConfig,
        ) ??
        Future.value();
  }

  /// 跳转至同步设备
  static Future toSyncDevice(
      SyncClinet client, SyncClientInfoModel info) async {
    await Get.toNamed(
      RoutePath.kLocalSyncDevice,
      arguments: {
        "client": client,
        "info": info,
      },
    );
  }
}
