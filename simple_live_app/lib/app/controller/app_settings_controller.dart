import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max;

import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/app_glass_mode.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/danmu_shield_preset.dart';
import 'package:simple_live_app/services/background_playback_service.dart';
import 'package:simple_live_app/services/app_icon_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/ohos_follow_widget_service.dart';
import 'package:simple_live_app/modules/live_room/player/live_player_layout.dart';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

enum DesktopMultiRoomMode {
  inline("多开同屏"),
  windows("独立窗口");

  final String label;
  const DesktopMultiRoomMode(this.label);
}

class AppSettingsController extends GetxController {
  static AppSettingsController get instance =>
      Get.find<AppSettingsController>();

  static const String _keywordShieldPrefix = "keyword:";
  static const String _userShieldPrefix = "user:";
  static const String kGlobalUserShieldSiteId = "__all__";
  static const danmuDensityOptions = [10, 20, 30, 50, 75, 100];
  static const int kDanmuDedupeModeUser = 0;
  static const int kDanmuDedupeModeStrict = 1;
  static const int kDanmuDedupeDefaultWindow = 10;
  static const int kDanmuDedupeStrictMinWindow = 5;
  static const int kDanmuDedupeMaxWindow = 100;
  static const int kDanmuDedupeStrictWarnWindow = 20;
  static const int kLiveEventFlowDefaultLimit = 100;
  static const int kLiveEventFlowMinLimit = 100;
  static const int kLiveEventFlowMaxLimit = 500;
  static const int kLiveEventFlowDefaultWindowSeconds = 30;
  static const int kLiveEventFlowMinWindowSeconds = 5;
  static const int kLiveEventFlowMaxWindowSeconds = 120;
  static const int kLiveEventFlowDefaultDisplaySeconds = 10;
  static const int kLiveEventFlowMinDisplaySeconds = 3;
  static const int kLiveEventFlowMaxDisplaySeconds = 60;
  static const int kLiveEventFlowDefaultMinCount = 5;
  static const int kLiveEventFlowMinCount = 2;
  static const int kLiveEventFlowMaxCount = 100;
  static const int kMultiRoomDefaultGap = 2;
  static const int kMultiRoomMinGap = 0;
  static const int kMultiRoomMaxGap = 24;
  static const int kShortcutDisabled = 0;
  static const List<String> followDisplayStyleOptions = [
    "default",
    "compact",
    "card",
  ];

  static final Map<int, String> liveRoomShortcutOptions = {
    kShortcutDisabled: "关闭",
    LogicalKeyboardKey.keyF.keyId: "F",
    LogicalKeyboardKey.keyD.keyId: "D",
    LogicalKeyboardKey.keyM.keyId: "M",
    LogicalKeyboardKey.keyR.keyId: "R",
    LogicalKeyboardKey.keyC.keyId: "C",
    LogicalKeyboardKey.keyQ.keyId: "Q",
    LogicalKeyboardKey.keyE.keyId: "E",
    LogicalKeyboardKey.keyT.keyId: "T",
    LogicalKeyboardKey.keyG.keyId: "G",
    LogicalKeyboardKey.keyB.keyId: "B",
    LogicalKeyboardKey.keyN.keyId: "N",
    LogicalKeyboardKey.arrowUp.keyId: "上方向键",
    LogicalKeyboardKey.arrowDown.keyId: "下方向键",
  };

  /// 缩放模式
  var scaleMode = 0.obs;

  var themeMode = 0.obs;

  var firstRun = false;

  @override
  void onInit() {
    _loadFromStorage();
    super.onInit();
  }

  void _loadFromStorage() {
    final storage = LocalStorageService.instance;
    iosNativeTabs.value =
        storage.getValue(LocalStorageService.kIosNativeTabs, false);
    themeMode.value = LocalStorageService.instance
        .getValue(LocalStorageService.kThemeMode, 0);
    glassMode.value = AppGlassMode.fromStorage(
      LocalStorageService.instance.getValue(
        LocalStorageService.kGlassMode,
        AppGlassMode.defaultMode.storageValue,
      ),
    );
    appIconVariant.value = AppIconVariant.fromStorage(
      LocalStorageService.instance.getValue(
        LocalStorageService.kAppIconVariant,
        AppIconVariant.modern.storageValue,
      ),
    ).storageValue;
    firstRun = LocalStorageService.instance
        .getValue(LocalStorageService.kFirstRun, true);
    danmuSize.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuSize, 16.0);
    danmuOpacity.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuOpacity, 1.0);
    danmuArea.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuArea, 0.8);
    danmuLineCount.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuLineCount, 8);
    final density = storage.getValue(LocalStorageService.kDanmuDensity, 100);
    danmuDensity.value = danmuDensityOptions.contains(density) ? density : 100;
    danmuMaxPerSecond.value =
        max(0, storage.getValue(LocalStorageService.kDanmuMaxPerSecond, 0));
    danmuMaxVisible.value =
        max(0, storage.getValue(LocalStorageService.kDanmuMaxVisible, 0));
    danmuSpeed.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuSpeed, 10.0);
    danmuEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuEnable, true);
    danmuRenderEmoji.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuRenderEmoji, true);
    danmuShieldEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuShieldEnable, true);
    danmuKeywordShieldEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuKeywordShieldEnable, true);
    danmuUserShieldEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuUserShieldEnable, true);
    danmuStrokeWidth.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuStrokeWidth, 2.0);
    danmuTopMargin.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuTopMargin, 0.0);
    danmuBottomMargin.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuBottomMargin, 0.0);
    danmuFontWeight.value = LocalStorageService.instance
        .getValue(LocalStorageService.kDanmuFontWeight, 4);
    contributionRankEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kContributionRankEnable, true);

    hardwareDecode.value = LocalStorageService.instance
        .getValue(LocalStorageService.kHardwareDecode, true);
    renderingAcceleration.value = LocalStorageService.instance.getValue(
      LocalStorageService.kRenderingAcceleration,
      true,
    );
    mobileTopExtraInset.value = _normalizeMobileExtraInset(
      LocalStorageService.instance.getValue(
        LocalStorageService.kMobileTopExtraInset,
        0,
      ),
    );
    mobileBottomExtraInset.value = _normalizeMobileExtraInset(
      LocalStorageService.instance.getValue(
        LocalStorageService.kMobileBottomExtraInset,
        0,
      ),
    );
    iosOriginalQualityPowerSaving.value = LocalStorageService.instance.getValue(
      LocalStorageService.kIosOriginalQualityPowerSaving,
      true,
    );
    chatTextSize.value = LocalStorageService.instance
        .getValue(LocalStorageService.kChatTextSize, 14.0);

    chatTextGap.value = LocalStorageService.instance
        .getValue(LocalStorageService.kChatTextGap, 4.0);

    chatBubbleStyle.value = LocalStorageService.instance.getValue(
      LocalStorageService.kChatBubbleStyle,
      false,
    );

    qualityLevel.value = LocalStorageService.instance
        .getValue(LocalStorageService.kQualityLevel, 1);
    qualityLevelCellular.value = LocalStorageService.instance
        .getValue(LocalStorageService.kQualityLevelCellular, 1);
    ohosAutoQualityDegrade.value = LocalStorageService.instance
        .getValue(LocalStorageService.kOhosAutoQualityDegrade, true);
    ohosNetworkFluctuationNotice.value = LocalStorageService.instance
        .getValue(LocalStorageService.kOhosNetworkFluctuationNotice, true);
    ohosPlaybackProfile.value = _normalizeOhosPlaybackProfile(
      LocalStorageService.instance.getValue(
        LocalStorageService.kOhosPlaybackProfile,
        kOhosPlaybackProfileStable,
      ),
    );

    autoExitEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kAutoExitEnable, false);

    autoExitDuration.value = LocalStorageService.instance
        .getValue(LocalStorageService.kAutoExitDuration, 60);

    roomAutoExitDuration.value = LocalStorageService.instance
        .getValue(LocalStorageService.kRoomAutoExitDuration, 60);

    playerCompatMode.value = LocalStorageService.instance
        .getValue(LocalStorageService.kPlayerCompatMode, false);

    playerAutoPause.value = LocalStorageService.instance
        .getValue(LocalStorageService.kPlayerAutoPause, false);
    allowBackgroundPlayback.value =
        _loadAllowBackgroundPlayback(playerAutoPause.value);

    playerForceHttps.value = LocalStorageService.instance
        .getValue(LocalStorageService.kPlayerForceHttps, false);
    autoSelectFastestLine.value = LocalStorageService.instance
        .getValue(LocalStorageService.kAutoSelectFastestLine, true);
    autoSwitchNextOnLiveEnd.value = LocalStorageService.instance.getValue(
      LocalStorageService.kAutoSwitchNextOnLiveEnd,
      false,
    );
    autoSwitchNextOnPlaybackFailure.value =
        LocalStorageService.instance.getValue(
      LocalStorageService.kAutoSwitchNextOnPlaybackFailure,
      false,
    );

    autoFullScreen.value = LocalStorageService.instance
        .getValue(LocalStorageService.kAutoFullScreen, false);
    autoPipOnExit.value = LocalStorageService.instance
        .getValue(LocalStorageService.kAutoPipOnExit, false);
    liveRoomHoldPreviewAudio.value = LocalStorageService.instance
        .getValue(LocalStorageService.kLiveRoomHoldPreviewAudio, false);
    playershowSuperChat.value = LocalStorageService.instance
        .getValue(LocalStorageService.kPlayerShowSuperChat, false);
    playerShowPlayUrl.value = LocalStorageService.instance
        .getValue(LocalStorageService.kPlayerShowPlayUrl, false);
    liveEventFlowEnable.value = LocalStorageService.instance.getValue(
      LocalStorageService.kLiveEventFlowEnable,
      false,
    );
    liveEventFlowLimit.value = _normalizeLiveEventFlowLimit(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveEventFlowLimit,
        kLiveEventFlowDefaultLimit,
      ),
    );
    liveEventFlowOverlayEnable.value = LocalStorageService.instance.getValue(
      LocalStorageService.kLiveEventFlowOverlayEnable,
      true,
    );
    liveEventFlowWindowSeconds.value = _normalizeLiveEventFlowWindowSeconds(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveEventFlowWindowSeconds,
        kLiveEventFlowDefaultWindowSeconds,
      ),
    );
    liveEventFlowDisplaySeconds.value = _normalizeLiveEventFlowDisplaySeconds(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveEventFlowDisplaySeconds,
        kLiveEventFlowDefaultDisplaySeconds,
      ),
    );
    liveEventFlowMinCount.value = _normalizeLiveEventFlowMinCount(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveEventFlowMinCount,
        kLiveEventFlowDefaultMinCount,
      ),
    );
    superChatSortDesc.value = LocalStorageService.instance
        .getValue(LocalStorageService.kSuperChatSortDesc, false);
    danmuDedupeEnable.value = LocalStorageService.instance.getValue(
      LocalStorageService.kDanmuDedupeEnable,
      false,
    );
    danmuDedupeMode.value = _normalizeDanmuDedupeMode(
      LocalStorageService.instance.getValue(
        LocalStorageService.kDanmuDedupeMode,
        kDanmuDedupeModeUser,
      ),
    );
    danmuDedupeWindow.value = _normalizeDanmuDedupeWindow(
      LocalStorageService.instance.getValue(
        LocalStorageService.kDanmuDedupeWindow,
        kDanmuDedupeDefaultWindow,
      ),
    );
    danmuDedupeStep.value = LocalStorageService.instance.getValue(
      LocalStorageService.kDanmuDedupeStep,
      2,
    );

    _loadDanmuDelaySettings();
    _loadUserRemarks();
    _loadShieldList();
    _loadShieldPresetList();

    scaleMode.value = LocalStorageService.instance.getValue(
      LocalStorageService.kPlayerScaleMode,
      0,
    );

    dualScreenLayoutMode.value = LivePlayerLayoutMode.fromStorage(
      LocalStorageService.instance.getValue(
        LocalStorageService.kPlayerDualScreenLayoutMode,
        LivePlayerLayoutMode.values.indexOf(
          LivePlayerLayoutMode.defaultMode,
        ),
      ),
    );

    playerVolume.value = LocalStorageService.instance.getValue(
      LocalStorageService.kPlayerVolume,
      100.0,
    );
    playerGestureControlEnable.value = LocalStorageService.instance.getValue(
      LocalStorageService.kPlayerGestureControlEnable,
      true,
    );
    pipHideDanmu.value = _loadPipHideDanmu();

    styleColor.value = LocalStorageService.instance
        .getValue(LocalStorageService.kStyleColor, 0xff3498db);

    isDynamic.value = LocalStorageService.instance
        .getValue(LocalStorageService.kIsDynamic, false);

    bilibiliLoginTip.value = LocalStorageService.instance
        .getValue(LocalStorageService.kBilibiliLoginTip, true);

    playerBufferSize.value = LocalStorageService.instance
        .getValue(LocalStorageService.kPlayerBufferSize, 32);

    logEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kLogEnable, false);
    if (logEnable.value) {
      Log.initWriter();
    }

    customPlayerOutput.value = LocalStorageService.instance
        .getValue(LocalStorageService.kCustomPlayerOutput, false);
    mpvProfile.value = LocalStorageService.instance
        .getValue(LocalStorageService.kMpvProfile, "balanced");
    mpvLiveLatencyMode.value = LocalStorageService.instance
        .getValue(LocalStorageService.kMpvLiveLatencyMode, "auto");
    mpvAdvancedOptions.value = LocalStorageService.instance
        .getValue(LocalStorageService.kMpvAdvancedOptions, "");
    importedMpvConfPath.value = LocalStorageService.instance
        .getValue(LocalStorageService.kImportedMpvConfPath, "");

    videoOutputDriver.value = LocalStorageService.instance.getValue(
      LocalStorageService.kVideoOutputDriver,
      Platform.isAndroid ? "gpu" : "libmpv",
    );

    audioOutputDriver.value = LocalStorageService.instance.getValue(
      LocalStorageService.kAudioOutputDriver,
      Platform.isAndroid
          ? "audiotrack"
          : Platform.isLinux
              ? "pulse"
              : Platform.isWindows
                  ? "wasapi"
                  : Platform.isIOS
                      ? "audiounit"
                      : Platform.isMacOS
                          ? "coreaudio"
                          : "sdl",
    );

    videoHardwareDecoder.value = LocalStorageService.instance.getValue(
      LocalStorageService.kVideoHardwareDecoder,
      Platform.isAndroid ? "auto-safe" : "auto",
    );

    autoUpdateFollowEnable.value = LocalStorageService.instance
        .getValue(LocalStorageService.kAutoUpdateFollowEnable, true);

    ohosBackgroundFollowCheck.value = LocalStorageService.instance
        .getValue(LocalStorageService.kOhosBackgroundFollowCheck, false);

    autoUpdateFollowDuration.value = LocalStorageService.instance
        .getValue(LocalStorageService.kUpdateFollowDuration, 10);

    updateFollowThreadCount.value = _normalizeUpdateFollowThreadCount(
      LocalStorageService.instance.getValue(
        LocalStorageService.kUpdateFollowThreadCount,
        0,
      ),
    );
    followPageSize.value = _normalizeFollowPageSize(
      LocalStorageService.instance.getValue(
        LocalStorageService.kFollowPageSize,
        kFollowPageSizeDefault,
      ),
    );

    lastSearchSiteId.value = LocalStorageService.instance.getValue(
      LocalStorageService.kLastSearchSiteId,
      Constant.kBiliBili,
    );

    followGroupMode.value = LocalStorageService.instance.getValue(
      LocalStorageService.kFollowGroupMode,
      "liveStatus",
    );
    followSelectedGroupId.value = LocalStorageService.instance.getValue(
      LocalStorageService.kFollowSelectedGroupId,
      "all",
    );
    followDisplayStyle.value = _normalizeFollowDisplayStyle(
      LocalStorageService.instance.getValue(
        LocalStorageService.kFollowDisplayStyle,
        "default",
      ),
    );
    followOnlyLive.value = LocalStorageService.instance.getValue(
      LocalStorageService.kFollowOnlyLive,
      false,
    );
    followRefreshOnEnter.value = LocalStorageService.instance.getValue(
      LocalStorageService.kFollowRefreshOnEnter,
      false,
    );
    followShowLiveCover.value = LocalStorageService.instance.getValue(
      LocalStorageService.kFollowShowLiveCover,
      false,
    );
    followShowSpecialFollow.value = LocalStorageService.instance.getValue(
      LocalStorageService.kFollowShowSpecialFollow,
      false,
    );

    rememberWindowPlacement.value = LocalStorageService.instance.getValue(
      LocalStorageService.kRememberWindowPlacement,
      false,
    );
    multiRoomGap.value = _normalizeMultiRoomGap(
      LocalStorageService.instance.getValue(
        LocalStorageService.kMultiRoomGap,
        kMultiRoomDefaultGap,
      ),
    );
    final savedMode = LocalStorageService.instance.getValue(
      LocalStorageService.kDesktopMultiRoomMode,
      "",
    );
    desktopMultiRoomMode.value = DesktopMultiRoomMode.values
        .firstWhereOrNull((mode) => mode.name == savedMode);
    multiRoomCollapseChat.value = LocalStorageService.instance.getValue(
      LocalStorageService.kMultiRoomCollapseChat,
      true,
    );
    multiRoomShowChatPanel.value = LocalStorageService.instance.getValue(
      LocalStorageService.kMultiRoomShowChatPanel,
      false,
    );
    multiRoomLowMemoryDegrade.value = LocalStorageService.instance.getValue(
      LocalStorageService.kMultiRoomLowMemoryDegrade,
      true,
    );
    multiRoomSingleAudio.value = LocalStorageService.instance.getValue(
      LocalStorageService.kMultiRoomSingleAudio,
      true,
    );
    multiRoomAdaptiveQuality.value = LocalStorageService.instance.getValue(
      LocalStorageService.kMultiRoomAdaptiveQuality,
      true,
    );
    fullScreenForceLandscape.value = LocalStorageService.instance.getValue(
      LocalStorageService.kFullScreenForceLandscape,
      false,
    );

    initSiteSort();
    initHiddenSiteIds();
    initHomeSort();
    initLiveRoomTabSort();
    initLiveRoomQuickAccessSettings();
    initLiveRoomShortcutSettings();
  }

  bool _loadPipHideDanmu() {
    final migrated = LocalStorageService.instance.getValue(
      LocalStorageService.kPIPHideDanmuDefaultMigrated,
      false,
    );
    if (!migrated &&
        !LocalStorageService.instance.settingsBox
            .containsKey(LocalStorageService.kPIPHideDanmu)) {
      LocalStorageService.instance
          .setValue(LocalStorageService.kPIPHideDanmuDefaultMigrated, true);
      return false;
    }
    return LocalStorageService.instance.getValue(
      LocalStorageService.kPIPHideDanmu,
      false,
    );
  }

  void initSiteSort() {
    final sort = LocalStorageService.instance
        .getValue(
          LocalStorageService.kSiteSort,
          Sites.allSites.keys.join(","),
        )
        .split(",");
    siteSort.value = _normalizeSiteSort(sort);
  }

  List<String> _normalizeSiteSort(Iterable<String> ids) {
    final sort = ids
        .map((item) => item.trim())
        .where((item) => Sites.allSites.containsKey(item))
        .toSet()
        .toList();
    for (final key in Sites.allSites.keys) {
      if (!sort.contains(key)) {
        sort.add(key);
      }
    }
    return sort;
  }

  void initHiddenSiteIds() {
    final storedIds = LocalStorageService.instance.getValue(
      LocalStorageService.kHiddenSiteIds,
      "",
    );
    _replaceHiddenSiteIds(_normalizeHiddenSiteIds(storedIds.split(",")));
  }

  Set<String> _normalizeHiddenSiteIds(Iterable<String> ids) {
    final hidden = ids
        .map((item) => item.trim())
        .where((item) => Sites.allSites.containsKey(item))
        .toSet();
    final order = siteSort.isEmpty ? Sites.allSites.keys.toList() : siteSort;
    if (order.isNotEmpty && order.every(hidden.contains)) {
      hidden.remove(order.first);
    }
    return hidden;
  }

  bool isSiteVisible(String id) => !hiddenSiteIds.contains(id);

  int get visibleSiteCount =>
      siteSort.where((id) => !hiddenSiteIds.contains(id)).length;

  bool setSiteVisible(String id, bool visible) {
    final siteId = id.trim();
    if (!Sites.allSites.containsKey(siteId)) {
      return false;
    }

    final hidden = hiddenSiteIds.toSet();
    if (visible) {
      hidden.remove(siteId);
    } else {
      if (hidden.contains(siteId)) {
        return true;
      }
      final visibleCount =
          siteSort.where((item) => !hidden.contains(item)).length;
      if (visibleCount <= 1) {
        return false;
      }
      hidden.add(siteId);
    }

    _replaceHiddenSiteIds(_normalizeHiddenSiteIds(hidden));
    _saveHiddenSiteIds();
    return true;
  }

  void _replaceHiddenSiteIds(Set<String> ids) {
    // Publish one complete snapshot: RxSet.assignAll briefly emits an empty set.
    // ignore: invalid_use_of_protected_member
    hiddenSiteIds.value = ids;
  }

  void _saveHiddenSiteIds() {
    final hidden = siteSort.where(hiddenSiteIds.contains).join(",");
    LocalStorageService.instance.setValue(
      LocalStorageService.kHiddenSiteIds,
      hidden,
    );
  }

  void initHomeSort() {
    var sort = LocalStorageService.instance
        .getValue(
          LocalStorageService.kHomeSort,
          Constant.allHomePages.keys.join(","),
        )
        .split(",");
    //如果数量与allSites的数量不一致，将缺失的添加上
    if (sort.length != Constant.allHomePages.length) {
      var keys = Constant.allHomePages.keys.toList();
      for (var i = 0; i < keys.length; i++) {
        if (!sort.contains(keys[i])) {
          sort.add(keys[i]);
        }
      }
    }

    homeSort.value = sort;
  }

  void initLiveRoomTabSort() {
    var sort = LocalStorageService.instance
        .getValue(
          LocalStorageService.kLiveRoomTabSort,
          Constant.allLiveRoomTabs.keys.join(","),
        )
        .split(",")
        .where((item) => item.trim().isNotEmpty)
        .toList();
    final keys = Constant.allLiveRoomTabs.keys.toList();
    sort.removeWhere((item) => !keys.contains(item));
    for (final key in keys) {
      if (!sort.contains(key)) {
        sort.add(key);
      }
    }
    liveRoomTabSort.value = sort;
  }

  void initLiveRoomQuickAccessSettings() {
    final keys = Constant.allLiveRoomQuickAccess.keys.toList();
    var sort = LocalStorageService.instance
        .getValue(
          LocalStorageService.kLiveRoomQuickAccessSort,
          keys.join(","),
        )
        .split(",")
        .where((item) => item.trim().isNotEmpty)
        .toList();
    sort.removeWhere((item) => !keys.contains(item));
    for (final key in keys) {
      if (!sort.contains(key)) {
        sort.add(key);
      }
    }
    liveRoomQuickAccessSort.value = sort;

    final enabledRaw = LocalStorageService.instance.getValue(
      LocalStorageService.kLiveRoomQuickAccessEnabled,
      keys.where((key) => key != "network_diagnostics").join(","),
    );
    final enabled =
        enabledRaw.split(",").where((item) => keys.contains(item)).toSet();
    liveRoomQuickAccessEnabled
      ..clear()
      ..addAll(enabled);
  }

  void initLiveRoomShortcutSettings() {
    liveRoomShortcutFullScreen.value = _normalizeLiveRoomShortcut(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveRoomShortcutFullScreen,
        LogicalKeyboardKey.keyF.keyId,
      ),
    );
    liveRoomShortcutDanmaku.value = _normalizeLiveRoomShortcut(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveRoomShortcutDanmaku,
        LogicalKeyboardKey.keyD.keyId,
      ),
    );
    liveRoomShortcutMute.value = _normalizeLiveRoomShortcut(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveRoomShortcutMute,
        LogicalKeyboardKey.keyM.keyId,
      ),
    );
    liveRoomShortcutRefresh.value = _normalizeLiveRoomShortcut(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveRoomShortcutRefresh,
        LogicalKeyboardKey.keyR.keyId,
      ),
    );
    liveRoomShortcutToggleChat.value = _normalizeLiveRoomShortcut(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveRoomShortcutToggleChat,
        LogicalKeyboardKey.keyC.keyId,
      ),
    );
    liveRoomShortcutVolumeUp.value = _normalizeLiveRoomShortcut(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveRoomShortcutVolumeUp,
        LogicalKeyboardKey.arrowUp.keyId,
      ),
    );
    liveRoomShortcutVolumeDown.value = _normalizeLiveRoomShortcut(
      LocalStorageService.instance.getValue(
        LocalStorageService.kLiveRoomShortcutVolumeDown,
        LogicalKeyboardKey.arrowDown.keyId,
      ),
    );
  }

  void setNoFirstRun() {
    LocalStorageService.instance.setValue(LocalStorageService.kFirstRun, false);
  }

  void changeTheme() {
    Utils.showDialogSafe<int>(
      context: Get.context!,
      builder: (_) => SimpleDialog(
        title: const Text("设置主题"),
        children: [
          RadioGroup<int>(
            groupValue: themeMode.value,
            onChanged: (e) {
              Get.back();
              setTheme(e ?? 0);
            },
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RadioListTile<int>(
                  title: Text("跟随系统"),
                  value: 0,
                ),
                RadioListTile<int>(
                  title: Text("浅色模式"),
                  value: 1,
                ),
                RadioListTile<int>(
                  title: Text("深色模式"),
                  value: 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void setTheme(int i) {
    themeMode.value = i;
    var mode = ThemeMode.values[i];

    LocalStorageService.instance.setValue(LocalStorageService.kThemeMode, i);
    Get.changeThemeMode(mode);
  }

  /// Selected quality for liquid-glass surfaces. The renderer may still cap
  /// this value according to platform capabilities; this is only the user's
  /// persisted preference.
  var glassMode = AppGlassMode.defaultMode.obs;

  /// Alias kept for callers that use the full setting name.
  Rx<AppGlassMode> get appGlassMode => glassMode;

  void setGlassMode(AppGlassMode mode) {
    glassMode.value = mode;
    LocalStorageService.instance.setValue(
      LocalStorageService.kGlassMode,
      mode.storageValue,
    );
  }

  void setAppGlassMode(AppGlassMode mode) => setGlassMode(mode);

  var appIconVariant = AppIconVariant.modern.storageValue.obs;
  var appIconChanging = false.obs;

  Future<String?> setAppIconVariant(String value) async {
    final variant = AppIconVariant.fromStorage(value);
    if (variant.storageValue == appIconVariant.value) {
      return null;
    }
    if (!AppIconService.isSupported) {
      return "当前系统不支持运行时切换应用图标";
    }

    appIconChanging.value = true;
    try {
      await AppIconService.setIcon(variant);
      appIconVariant.value = variant.storageValue;
      await LocalStorageService.instance.setValue(
        LocalStorageService.kAppIconVariant,
        variant.storageValue,
      );
      return null;
    } catch (error, stackTrace) {
      Log.logPrint("切换应用图标失败: $error\n$stackTrace");
      return "切换失败，请稍后重试";
    } finally {
      appIconChanging.value = false;
    }
  }

  var hardwareDecode = true.obs;
  void setHardwareDecode(bool e) {
    hardwareDecode.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kHardwareDecode, e);
  }

  final renderingAcceleration = true.obs;
  void setRenderingAcceleration(bool value) {
    renderingAcceleration.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kRenderingAcceleration,
      value,
    );
  }

  static int _normalizeMobileExtraInset(Object? value) {
    final parsed = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    return parsed.clamp(0, 80).toInt();
  }

  final mobileTopExtraInset = 0.obs;
  void setMobileTopExtraInset(int value) {
    final normalized = _normalizeMobileExtraInset(value);
    mobileTopExtraInset.value = normalized;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMobileTopExtraInset,
      normalized,
    );
  }

  final mobileBottomExtraInset = 0.obs;
  void setMobileBottomExtraInset(int value) {
    final normalized = _normalizeMobileExtraInset(value);
    mobileBottomExtraInset.value = normalized;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMobileBottomExtraInset,
      normalized,
    );
  }

  var iosOriginalQualityPowerSaving = true.obs;
  void setIosOriginalQualityPowerSaving(bool e) {
    iosOriginalQualityPowerSaving.value = e;
    LocalStorageService.instance.setValue(
      LocalStorageService.kIosOriginalQualityPowerSaving,
      e,
    );
  }

  var chatTextSize = 14.0.obs;
  void setChatTextSize(double e) {
    chatTextSize.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kChatTextSize, e);
  }

  var chatTextGap = 4.0.obs;
  void setChatTextGap(double e) {
    chatTextGap.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kChatTextGap, e);
  }

  var chatBubbleStyle = false.obs;
  void setChatBubbleStyle(bool e) {
    chatBubbleStyle.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kChatBubbleStyle, e);
  }

  var danmuSize = 16.0.obs;
  void setDanmuSize(double e) {
    danmuSize.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kDanmuSize, e);
  }

  var danmuSpeed = 10.0.obs;
  void setDanmuSpeed(double e) {
    danmuSpeed.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kDanmuSpeed, e);
  }

  var danmuArea = 0.8.obs;
  void setDanmuArea(double e) {
    danmuArea.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kDanmuArea, e);
  }

  var danmuLineCount = 8.obs;
  void setDanmuLineCount(int e) {
    final value = e.clamp(0, 40).toInt();
    danmuLineCount.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuLineCount, value);
  }

  final RxInt danmuDensity = 100.obs;
  Future<void> setDanmuDensity(int value) async {
    if (!danmuDensityOptions.contains(value)) return;
    danmuDensity.value = value;
    await LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuDensity, value);
  }

  final RxInt danmuMaxPerSecond = 0.obs;
  Future<void> setDanmuMaxPerSecond(int value) async {
    final limit = max(0, value);
    danmuMaxPerSecond.value = limit;
    await LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuMaxPerSecond, limit);
  }

  final RxInt danmuMaxVisible = 0.obs;
  Future<void> setDanmuMaxVisible(int value) async {
    final limit = max(0, value);
    danmuMaxVisible.value = limit;
    await LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuMaxVisible, limit);
  }

  var danmuDelayMs = 0.obs;
  RxMap<String, int> danmuDelayBySite = <String, int>{}.obs;

  void _loadDanmuDelaySettings() {
    final rawValue = LocalStorageService.instance.getValue(
      LocalStorageService.kDanmuDelay,
      "",
    );
    final delayMap = <String, int>{};
    if (rawValue.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawValue);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final key = entry.key.toString().trim();
            final value = int.tryParse(entry.value.toString()) ?? 0;
            if (key.isEmpty) {
              continue;
            }
            delayMap[key] = value.clamp(0, 5000);
          }
        }
      } catch (e) {
        Log.d("加载弹幕延迟设置失败: $e");
      }
    }
    danmuDelayMs.value = (delayMap.remove("global") ?? 0).clamp(0, 5000);
    danmuDelayBySite.assignAll(delayMap);
  }

  Future<void> _saveDanmuDelaySettings() {
    final payload = <String, int>{"global": danmuDelayMs.value};
    for (final entry in danmuDelayBySite.entries) {
      payload[entry.key] = entry.value.clamp(0, 5000);
    }
    return LocalStorageService.instance.setValue(
      LocalStorageService.kDanmuDelay,
      jsonEncode(payload),
    );
  }

  int getDanmuDelayMs([String? siteId]) {
    final value = siteId == null || siteId.trim().isEmpty
        ? danmuDelayMs.value
        : danmuDelayBySite[siteId.trim()] ?? danmuDelayMs.value;
    return value.clamp(0, 5000);
  }

  Future<void> setDanmuDelayMs(int value, {String? siteId}) async {
    final safeValue = value.clamp(0, 5000);
    if (siteId == null || siteId.trim().isEmpty) {
      danmuDelayMs.value = safeValue;
    } else {
      danmuDelayBySite[siteId.trim()] = safeValue;
      danmuDelayBySite.refresh();
    }
    await _saveDanmuDelaySettings();
  }

  double estimateDanmuTextHeight({
    double? fontSize,
    double? strokeWidth,
    FontWeight? fontWeight,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: '测试vjgpqa',
        style: TextStyle(
          fontSize: fontSize ?? danmuSize.value,
          fontWeight: fontWeight ?? _danmuFontWeightValue,
          fontFamily: Platform.isWindows ? "Microsoft YaHei" : null,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth ?? danmuStrokeWidth.value
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = Colors.black,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    return painter.height;
  }

  int estimateDanmuMaxVisibleLineCount({
    required double viewportHeight,
    double? area,
    double? fontSize,
  }) {
    if (viewportHeight <= 0) {
      return 1;
    }
    final itemHeight = estimateDanmuTextHeight(fontSize: fontSize);
    final safeArea = (area ?? danmuArea.value).clamp(0.1, 1.0).toDouble();
    final maxRows = ((viewportHeight / itemHeight) * safeArea).floor();
    return maxRows.clamp(1, 40).toInt();
  }

  int resolveDanmuTargetLineCount({
    required double viewportHeight,
    double? area,
    double? fontSize,
    int? lineCount,
  }) {
    final requestedLines = lineCount ?? danmuLineCount.value;
    if (requestedLines <= 0) {
      return 0;
    }
    if (viewportHeight <= 0) {
      return requestedLines.clamp(1, 40).toInt();
    }
    final maxLines = estimateDanmuMaxVisibleLineCount(
      viewportHeight: viewportHeight,
      area: area,
      fontSize: fontSize,
    );
    return requestedLines.clamp(1, maxLines).toInt();
  }

  double resolveDanmuEffectiveArea({
    required double viewportHeight,
    double? area,
    double? fontSize,
    int? lineCount,
  }) {
    final safeArea = (area ?? danmuArea.value).clamp(0.1, 1.0).toDouble();
    final targetLines = resolveDanmuTargetLineCount(
      viewportHeight: viewportHeight,
      area: safeArea,
      fontSize: fontSize,
      lineCount: lineCount,
    );
    if (targetLines <= 0) {
      return 0.0;
    }
    if (viewportHeight <= 0) {
      return safeArea;
    }
    final itemHeight = estimateDanmuTextHeight(fontSize: fontSize);
    final lineHeight = resolveDanmuLineHeight(
      viewportHeight: viewportHeight,
      area: safeArea,
      fontSize: fontSize,
      lineCount: targetLines,
    );
    final targetArea = (targetLines * itemHeight * lineHeight) / viewportHeight;
    return targetArea.clamp(0.0, safeArea).toDouble();
  }

  double resolveDanmuLineHeight({
    required double viewportHeight,
    double? area,
    double? fontSize,
    int? lineCount,
  }) {
    final targetLines = resolveDanmuTargetLineCount(
      viewportHeight: viewportHeight,
      area: area,
      fontSize: fontSize,
      lineCount: lineCount,
    );
    if (targetLines <= 0) {
      return 1.0;
    }
    if (viewportHeight <= 0) {
      return 1.2;
    }
    final safeArea = (area ?? danmuArea.value).clamp(0.1, 1.0).toDouble();
    final itemHeight = estimateDanmuTextHeight(fontSize: fontSize);
    final lineHeight = ((viewportHeight * safeArea) / itemHeight) / targetLines;
    return lineHeight.clamp(1.0, 3.0).toDouble();
  }

  int resolveDanmuActualLineCount({
    required double viewportHeight,
    double? area,
    double? fontSize,
    int? lineCount,
  }) {
    return resolveDanmuTargetLineCount(
      viewportHeight: viewportHeight,
      area: area,
      fontSize: fontSize,
      lineCount: lineCount,
    );
  }

  int estimateDanmuSparseWarningThreshold({
    required double viewportHeight,
    double? area,
    double? fontSize,
  }) {
    final maxLines = estimateDanmuMaxVisibleLineCount(
      viewportHeight: viewportHeight,
      area: area,
      fontSize: fontSize,
    );
    return (maxLines * 0.35).round().clamp(3, 12);
  }

  var danmuOpacity = 1.0.obs;
  void setDanmuOpacity(double e) {
    danmuOpacity.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kDanmuOpacity, e);
  }

  var danmuEnable = true.obs;
  void setDanmuEnable(bool e) {
    danmuEnable.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kDanmuEnable, e);
  }

  var danmuRenderEmoji = true.obs;
  void setDanmuRenderEmoji(bool e) {
    danmuRenderEmoji.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuRenderEmoji, e);
  }

  var danmuStrokeWidth = 2.0.obs;
  void setDanmuStrokeWidth(double e) {
    danmuStrokeWidth.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuStrokeWidth, e);
  }

  var danmuFontWeight = 4.obs;
  void setDanmuFontWeight(int e) {
    danmuFontWeight.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuFontWeight, e);
  }

  FontWeight get _danmuFontWeightValue =>
      FontWeight.values[danmuFontWeight.value.clamp(1, 9) - 1];

  var contributionRankEnable = true.obs;
  void setContributionRankEnable(bool e) {
    contributionRankEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kContributionRankEnable, e);
  }

  var qualityLevel = 1.obs;
  void setQualityLevel(int level) {
    qualityLevel.value = level;
    LocalStorageService.instance
        .setValue(LocalStorageService.kQualityLevel, level);
  }

  var qualityLevelCellular = 1.obs;
  void setQualityLevelCellular(int level) {
    qualityLevelCellular.value = level;
    LocalStorageService.instance
        .setValue(LocalStorageService.kQualityLevelCellular, level);
  }

  var ohosAutoQualityDegrade = true.obs;
  void setOhosAutoQualityDegrade(bool value) {
    ohosAutoQualityDegrade.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kOhosAutoQualityDegrade, value);
  }

  var ohosNetworkFluctuationNotice = true.obs;
  void setOhosNetworkFluctuationNotice(bool value) {
    ohosNetworkFluctuationNotice.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kOhosNetworkFluctuationNotice, value);
  }

  static const String kOhosPlaybackProfileStable = "stable";
  static const String kOhosPlaybackProfileLowLatencyExperimental =
      "lowLatencyExperimental";

  String _normalizeOhosPlaybackProfile(String value) {
    if (value == kOhosPlaybackProfileLowLatencyExperimental) {
      return value;
    }
    return kOhosPlaybackProfileStable;
  }

  var ohosPlaybackProfile = kOhosPlaybackProfileStable.obs;
  void setOhosPlaybackProfile(String value) {
    final normalized = _normalizeOhosPlaybackProfile(value);
    ohosPlaybackProfile.value = normalized;
    LocalStorageService.instance.setValue(
      LocalStorageService.kOhosPlaybackProfile,
      normalized,
    );
  }

  var autoExitEnable = false.obs;
  Future<void> setAutoExitEnable(bool e) async {
    autoExitEnable.value = e;
    await LocalStorageService.instance.setValue(
      LocalStorageService.kAutoExitEnable,
      e,
    );
  }

  var autoExitDuration = 60.obs;
  void setAutoExitDuration(int e) {
    autoExitDuration.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kAutoExitDuration, e);
  }

  var roomAutoExitDuration = 60.obs;
  void setRoomAutoExitDuration(int e) {
    roomAutoExitDuration.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kRoomAutoExitDuration, e);
  }

  var playerCompatMode = false.obs;
  void setPlayerCompatMode(bool e) {
    playerCompatMode.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kPlayerCompatMode, e);
  }

  var playerBufferSize = 32.obs;
  void setPlayerBufferSize(int e) {
    playerBufferSize.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kPlayerBufferSize, e);
  }

  var playerAutoPause = false.obs;
  void setPlayerAutoPause(bool e) {
    playerAutoPause.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kPlayerAutoPause, e);
  }

  bool _loadAllowBackgroundPlayback(bool legacyAutoPause) {
    final box = LocalStorageService.instance.settingsBox;
    if (box.containsKey(LocalStorageService.kAllowBackgroundPlayback)) {
      return LocalStorageService.instance.getValue(
        LocalStorageService.kAllowBackgroundPlayback,
        true,
      );
    }
    final value = !legacyAutoPause;
    LocalStorageService.instance.setValue(
      LocalStorageService.kAllowBackgroundPlayback,
      value,
    );
    return value;
  }

  var allowBackgroundPlayback = true.obs;
  void setAllowBackgroundPlayback(bool e) {
    allowBackgroundPlayback.value = e;
    playerAutoPause.value = !e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kAllowBackgroundPlayback, e);
    LocalStorageService.instance
        .setValue(LocalStorageService.kPlayerAutoPause, !e);
    if (Platform.operatingSystem == 'ohos') {
      BackgroundPlaybackService.instance.syncOhosEnabled(e);
    }
  }

  var autoFullScreen = false.obs;
  void setAutoFullScreen(bool e) {
    autoFullScreen.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kAutoFullScreen, e);
  }

  var autoSwitchNextOnLiveEnd = false.obs;
  void setAutoSwitchNextOnLiveEnd(bool e) {
    autoSwitchNextOnLiveEnd.value = e;
    LocalStorageService.instance.setValue(
      LocalStorageService.kAutoSwitchNextOnLiveEnd,
      e,
    );
  }

  var autoSwitchNextOnPlaybackFailure = false.obs;
  void setAutoSwitchNextOnPlaybackFailure(bool e) {
    autoSwitchNextOnPlaybackFailure.value = e;
    LocalStorageService.instance.setValue(
      LocalStorageService.kAutoSwitchNextOnPlaybackFailure,
      e,
    );
  }

  var autoPipOnExit = false.obs;
  void setAutoPipOnExit(bool e) {
    autoPipOnExit.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kAutoPipOnExit, e);
  }

  /// 长按关注项预览时是否允许预览播放器临时接管声音。
  var liveRoomHoldPreviewAudio = false.obs;
  void setLiveRoomHoldPreviewAudio(bool value) {
    liveRoomHoldPreviewAudio.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kLiveRoomHoldPreviewAudio,
      value,
    );
  }

  var playershowSuperChat = false.obs;
  void setPlayerShowSuperChat(bool e) {
    playershowSuperChat.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kPlayerShowSuperChat, e);
  }

  var playerShowPlayUrl = false.obs;
  void setPlayerShowPlayUrl(bool e) {
    playerShowPlayUrl.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kPlayerShowPlayUrl, e);
  }

  var danmuShieldEnable = true.obs;
  void setDanmuShieldEnable(bool e) {
    danmuShieldEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuShieldEnable, e);
  }

  var danmuKeywordShieldEnable = true.obs;
  void setDanmuKeywordShieldEnable(bool e) {
    danmuKeywordShieldEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuKeywordShieldEnable, e);
  }

  var danmuUserShieldEnable = true.obs;
  void setDanmuUserShieldEnable(bool e) {
    danmuUserShieldEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuUserShieldEnable, e);
  }

  RxSet<String> shieldList = <String>{}.obs;
  RxSet<String> userShieldList = <String>{}.obs;
  RxMap<String, List<String>> userShieldGroups = <String, List<String>>{}.obs;
  RxList<DanmuShieldPreset> shieldPresetList = <DanmuShieldPreset>[].obs;
  RxMap<String, String> userRemarks = <String, String>{}.obs;

  Iterable<String> get allShieldValues =>
      LocalStorageService.instance.shieldBox.values.cast<String>();

  String _normalizeShieldSiteId(String? siteId) {
    final value = siteId?.trim() ?? "";
    if (value.isEmpty) {
      return kGlobalUserShieldSiteId;
    }
    if (value == kGlobalUserShieldSiteId || Sites.allSites.containsKey(value)) {
      return value;
    }
    return kGlobalUserShieldSiteId;
  }

  String resolveShieldSiteLabel(String? siteId) {
    final value = _normalizeShieldSiteId(siteId);
    if (value == kGlobalUserShieldSiteId) {
      return "全平台";
    }
    return Sites.allSites[value]?.name ?? value;
  }

  String _buildShieldStorageValue(
    String value, {
    required bool isUser,
    String? siteId,
  }) {
    if (!isUser) {
      return "$_keywordShieldPrefix$value";
    }
    final siteKey = _normalizeShieldSiteId(siteId);
    if (siteKey == kGlobalUserShieldSiteId) {
      return "$_userShieldPrefix$value";
    }
    return "$_userShieldPrefix$siteKey:$value";
  }

  MapEntry<String, String>? _parseUserShieldStorageValue(String rawValue) {
    final value = rawValue.substring(_userShieldPrefix.length).trim();
    if (value.isEmpty) {
      return null;
    }

    final separatorIndex = value.indexOf(":");
    if (separatorIndex <= 0) {
      return MapEntry(kGlobalUserShieldSiteId, value);
    }

    final siteId = value.substring(0, separatorIndex).trim();
    final userName = value.substring(separatorIndex + 1).trim();
    if (userName.isEmpty) {
      return null;
    }
    if (siteId == kGlobalUserShieldSiteId ||
        Sites.allSites.containsKey(siteId)) {
      return MapEntry(_normalizeShieldSiteId(siteId), userName);
    }
    return MapEntry(kGlobalUserShieldSiteId, value);
  }

  void _setUserShieldGroupValues(String siteId, Iterable<String> values) {
    final safeSiteId = _normalizeShieldSiteId(siteId);
    final normalized = values
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (normalized.isEmpty) {
      userShieldGroups.remove(safeSiteId);
    } else {
      userShieldGroups[safeSiteId] = normalized;
    }
  }

  void _refreshUserShieldList() {
    final allValues = <String>{};
    for (final values in userShieldGroups.values) {
      allValues.addAll(values);
    }
    final normalized = allValues.toList()..sort();
    userShieldList
      ..clear()
      ..addAll(normalized);
    userShieldGroups.refresh();
  }

  List<String> getUserShieldValues({
    String? siteId,
    bool includeGlobal = false,
  }) {
    final safeSiteId = _normalizeShieldSiteId(siteId);
    final values = <String>{};
    if (safeSiteId == kGlobalUserShieldSiteId) {
      values.addAll(
        userShieldGroups[kGlobalUserShieldSiteId] ?? const <String>[],
      );
    } else {
      values.addAll(userShieldGroups[safeSiteId] ?? const <String>[]);
      if (includeGlobal) {
        values.addAll(
          userShieldGroups[kGlobalUserShieldSiteId] ?? const <String>[],
        );
      }
    }
    final result = values.toList()..sort();
    return result;
  }

  Map<String, List<String>> getUserShieldGroupSnapshot() {
    final snapshot = <String, List<String>>{};
    for (final entry in userShieldGroups.entries) {
      final values = entry.value
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      if (values.isEmpty) {
        continue;
      }
      snapshot[entry.key] = values;
    }
    return snapshot;
  }

  void _loadShieldList() {
    final keywords = <String>{};
    final userGroupValues = <String, Set<String>>{};
    for (final rawValue in allShieldValues) {
      final value = rawValue.trim();
      if (value.isEmpty) {
        continue;
      }
      if (value.startsWith(_userShieldPrefix)) {
        final parsed = _parseUserShieldStorageValue(value);
        if (parsed != null) {
          userGroupValues
              .putIfAbsent(parsed.key, () => <String>{})
              .add(parsed.value);
        }
        continue;
      }
      if (value.startsWith(_keywordShieldPrefix)) {
        keywords.add(value.substring(_keywordShieldPrefix.length));
        continue;
      }
      keywords.add(value);
    }
    shieldList
      ..clear()
      ..addAll(keywords);
    userShieldGroups.clear();
    for (final entry in userGroupValues.entries) {
      _setUserShieldGroupValues(entry.key, entry.value);
    }
    _refreshUserShieldList();
  }

  void _loadShieldPresetList() {
    final presets = <DanmuShieldPreset>[];
    for (final entry
        in LocalStorageService.instance.shieldPresetBox.toMap().entries) {
      final name = entry.key.toString().trim();
      final rawValue = entry.value.toString().trim();
      if (name.isEmpty || rawValue.isEmpty) {
        continue;
      }
      try {
        final decoded = jsonDecode(rawValue);
        if (decoded is! Map) {
          continue;
        }
        final keywordValues = (decoded['keywords'] as List? ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
        final globalUsers = (decoded['users'] as List? ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
        final userGroups = <String, List<String>>{};
        final rawUserGroups = decoded['userGroups'];
        if (rawUserGroups is Map) {
          for (final rawEntry in rawUserGroups.entries) {
            final siteId = _normalizeShieldSiteId(rawEntry.key.toString());
            final values = (rawEntry.value as List? ?? const [])
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toSet()
                .toList()
              ..sort();
            if (values.isEmpty) {
              continue;
            }
            userGroups[siteId] = values;
          }
        }
        if (globalUsers.isNotEmpty) {
          userGroups[kGlobalUserShieldSiteId] = {
            ...globalUsers,
            ...?userGroups[kGlobalUserShieldSiteId],
          }.toList()
            ..sort();
        }
        presets.add(
          DanmuShieldPreset(
            name: name,
            keywords: keywordValues,
            users: globalUsers,
            userGroups: userGroups,
          ),
        );
      } catch (e) {
        Log.d("加载历史屏蔽预设失败: $e");
      }
    }
    presets.sort((a, b) => a.name.compareTo(b.name));
    shieldPresetList.assignAll(presets);
  }

  void refreshShieldData() {
    _loadShieldList();
    _loadShieldPresetList();
  }

  void reloadFromStorage() {
    _loadFromStorage();
  }

  void importShieldValue(String rawValue) {
    final value = rawValue.trim();
    if (value.isEmpty) {
      return;
    }
    if (value.startsWith(_userShieldPrefix)) {
      final parsed = _parseUserShieldStorageValue(value);
      if (parsed != null) {
        addUserShieldList(parsed.value, siteId: parsed.key);
      }
      return;
    }
    if (value.startsWith(_keywordShieldPrefix)) {
      addShieldList(value.substring(_keywordShieldPrefix.length));
      return;
    }
    addShieldList(value);
  }

  void addShieldList(String e) {
    final value = e.trim();
    if (value.isEmpty) {
      return;
    }
    final storageValue = _buildShieldStorageValue(value, isUser: false);
    shieldList.add(value);
    LocalStorageService.instance.shieldBox.delete(value);
    LocalStorageService.instance.shieldBox.put(storageValue, storageValue);
  }

  void removeShieldList(String e) {
    final value = e.trim();
    final storageValue = _buildShieldStorageValue(value, isUser: false);
    shieldList.remove(value);
    LocalStorageService.instance.shieldBox.delete(value);
    LocalStorageService.instance.shieldBox.delete(storageValue);
  }

  Future<bool> updateShieldList(String oldValue, String newValue) async {
    final oldText = oldValue.trim();
    final newText = newValue.trim();
    if (oldText.isEmpty || newText.isEmpty) {
      return false;
    }
    if (oldText == newText) {
      return true;
    }
    removeShieldList(oldText);
    addShieldList(newText);
    return true;
  }

  void addUserShieldList(String e, {String? siteId}) {
    final value = e.trim();
    if (value.isEmpty) {
      return;
    }
    final safeSiteId = _normalizeShieldSiteId(siteId);
    final storageValue = _buildShieldStorageValue(
      value,
      isUser: true,
      siteId: safeSiteId,
    );
    final current = {...getUserShieldValues(siteId: safeSiteId), value}.toList()
      ..sort();
    _setUserShieldGroupValues(safeSiteId, current);
    _refreshUserShieldList();
    LocalStorageService.instance.shieldBox.put(storageValue, storageValue);
  }

  void removeUserShieldList(String e, {String? siteId}) {
    final value = e.trim();
    final safeSiteId = _normalizeShieldSiteId(siteId);
    final storageValue = _buildShieldStorageValue(
      value,
      isUser: true,
      siteId: safeSiteId,
    );
    final current = {...getUserShieldValues(siteId: safeSiteId)}..remove(value);
    _setUserShieldGroupValues(safeSiteId, current);
    _refreshUserShieldList();
    LocalStorageService.instance.shieldBox.delete(storageValue);
    if (safeSiteId == kGlobalUserShieldSiteId) {
      LocalStorageService.instance.shieldBox
          .delete("$_userShieldPrefix$kGlobalUserShieldSiteId:$value");
    }
  }

  Future<bool> updateUserShieldList(
    String oldValue,
    String newValue, {
    String? siteId,
  }) async {
    final oldText = oldValue.trim();
    final newText = newValue.trim();
    if (oldText.isEmpty || newText.isEmpty) {
      return false;
    }
    if (oldText == newText) {
      return true;
    }
    removeUserShieldList(oldText, siteId: siteId);
    addUserShieldList(newText, siteId: siteId);
    return true;
  }

  bool isUserShielded(String userName, {String? siteId}) {
    final value = userName.trim();
    if (value.isEmpty) {
      return false;
    }
    final safeSiteId = _normalizeShieldSiteId(siteId);
    if ((userShieldGroups[kGlobalUserShieldSiteId] ?? const <String>[])
        .contains(value)) {
      return true;
    }
    if (safeSiteId == kGlobalUserShieldSiteId) {
      return false;
    }
    return (userShieldGroups[safeSiteId] ?? const <String>[]).contains(value);
  }

  bool shouldShieldUser(String userName, {String? siteId}) {
    if (!danmuShieldEnable.value || !danmuUserShieldEnable.value) {
      return false;
    }
    return isUserShielded(userName, siteId: siteId);
  }

  DanmuShieldPreset? _findShieldPreset(String name) {
    final value = name.trim();
    if (value.isEmpty) {
      return null;
    }
    for (final preset in shieldPresetList) {
      if (preset.name == value) {
        return preset;
      }
    }
    return null;
  }

  Future<bool> saveShieldPreset(String name) async {
    final value = name.trim();
    if (value.isEmpty) {
      return false;
    }
    final preset = DanmuShieldPreset(
      name: value,
      keywords: shieldList.toList()..sort(),
      users: getUserShieldValues(siteId: kGlobalUserShieldSiteId),
      userGroups: getUserShieldGroupSnapshot(),
    );
    await LocalStorageService.instance.shieldPresetBox.put(
      value,
      jsonEncode(preset.toJson()),
    );
    _loadShieldPresetList();
    return true;
  }

  Future<bool> applyShieldPreset(String name) async {
    final preset = _findShieldPreset(name);
    if (preset == null) {
      return false;
    }
    await clearShieldList();
    for (final keyword in preset.keywords) {
      addShieldList(keyword);
    }
    final userGroups = preset.userGroups.isNotEmpty
        ? preset.userGroups
        : {
            if (preset.users.isNotEmpty) kGlobalUserShieldSiteId: preset.users,
          };
    for (final entry in userGroups.entries) {
      for (final user in entry.value) {
        addUserShieldList(user, siteId: entry.key);
      }
    }
    setDanmuShieldEnable(true);
    setDanmuKeywordShieldEnable(true);
    setDanmuUserShieldEnable(true);
    return true;
  }

  Future<bool> deleteShieldPreset(String name) async {
    final value = name.trim();
    if (value.isEmpty) {
      return false;
    }
    await LocalStorageService.instance.shieldPresetBox.delete(value);
    _loadShieldPresetList();
    return true;
  }

  Future clearShieldList() async {
    shieldList.clear();
    userShieldList.clear();
    userShieldGroups.clear();
    await LocalStorageService.instance.shieldBox.clear();
  }

  Future<void> clearKeywordShieldList() async {
    final keysToDelete = <dynamic>[];
    for (final entry
        in LocalStorageService.instance.shieldBox.toMap().entries) {
      final value = entry.value.toString().trim();
      if (value.isEmpty) {
        keysToDelete.add(entry.key);
        continue;
      }
      if (!value.startsWith(_userShieldPrefix)) {
        keysToDelete.add(entry.key);
      }
    }
    shieldList.clear();
    if (keysToDelete.isNotEmpty) {
      await LocalStorageService.instance.shieldBox.deleteAll(keysToDelete);
    }
  }

  Future<void> clearUserShieldList({String? siteId}) async {
    final safeSiteId = siteId == null ? null : _normalizeShieldSiteId(siteId);
    final keysToDelete = <dynamic>[];
    for (final entry
        in LocalStorageService.instance.shieldBox.toMap().entries) {
      final value = entry.value.toString().trim();
      if (!value.startsWith(_userShieldPrefix)) {
        continue;
      }
      if (safeSiteId == null) {
        keysToDelete.add(entry.key);
        continue;
      }
      final parsed = _parseUserShieldStorageValue(value);
      if (parsed != null && parsed.key == safeSiteId) {
        keysToDelete.add(entry.key);
      }
    }
    if (safeSiteId == null) {
      userShieldList.clear();
      userShieldGroups.clear();
    } else {
      userShieldGroups.remove(safeSiteId);
      _refreshUserShieldList();
    }
    if (keysToDelete.isNotEmpty) {
      await LocalStorageService.instance.shieldBox.deleteAll(keysToDelete);
    }
  }

  void _loadUserRemarks() {
    final rawValue = LocalStorageService.instance.getValue(
      LocalStorageService.kUserRemarks,
      "",
    );
    final remarks = <String, String>{};
    if (rawValue.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawValue);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final key = entry.key.toString().trim();
            final value = entry.value.toString().trim();
            if (key.isEmpty || value.isEmpty) {
              continue;
            }
            remarks[key] = value;
          }
        }
      } catch (e) {
        Log.d("加载用户备注失败: $e");
      }
    }
    userRemarks.assignAll(remarks);
  }

  Future<void> _saveUserRemarks() {
    return LocalStorageService.instance.setValue(
      LocalStorageService.kUserRemarks,
      jsonEncode(userRemarks),
    );
  }

  String _buildUserRemarkKey(String siteId, String userName) {
    return "${_normalizeShieldSiteId(siteId)}::${userName.trim()}";
  }

  String? getUserRemark(
    String userName, {
    required String siteId,
  }) {
    final key = _buildUserRemarkKey(siteId, userName);
    final value = userRemarks[key]?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }
    return value;
  }

  Future<void> setUserRemark({
    required String siteId,
    required String userName,
    String? remark,
  }) async {
    final normalizedUserName = userName.trim();
    if (normalizedUserName.isEmpty) {
      return;
    }
    final key = _buildUserRemarkKey(siteId, normalizedUserName);
    final value = remark?.trim() ?? "";
    if (value.isEmpty) {
      userRemarks.remove(key);
    } else {
      userRemarks[key] = value;
    }
    userRemarks.refresh();
    await _saveUserRemarks();
  }

  String generateShieldPresetJson() {
    final payload = {
      "version": 2,
      "exportedAt": DateTime.now().toIso8601String(),
      "current": {
        "keywords": shieldList.toList()..sort(),
        "users": getUserShieldValues(siteId: kGlobalUserShieldSiteId),
        "userGroups": getUserShieldGroupSnapshot(),
      },
      "presets": shieldPresetList
          .map(
            (preset) => {
              "name": preset.name,
              "keywords": preset.keywords,
              "users": preset.users,
              "userGroups": preset.userGroups,
            },
          )
          .toList(),
    };
    return const JsonEncoder.withIndent("  ").convert(payload);
  }

  Future<void> importShieldPresetJson(
    String content, {
    bool applyCurrent = true,
  }) async {
    final decoded = jsonDecode(content);
    final presets = <DanmuShieldPreset>[];
    DanmuShieldPreset? currentPreset;

    DanmuShieldPreset? parsePreset(dynamic rawPreset, {String? fallbackName}) {
      if (rawPreset is! Map) {
        return null;
      }
      final name =
          (rawPreset["name"]?.toString().trim() ?? fallbackName ?? "").trim();
      final keywords = (rawPreset["keywords"] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      final users = (rawPreset["users"] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      final groups = <String, List<String>>{};
      final rawGroups = rawPreset["userGroups"];
      if (rawGroups is Map) {
        for (final entry in rawGroups.entries) {
          final groupValues = (entry.value as List? ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
          if (groupValues.isEmpty) {
            continue;
          }
          groups[_normalizeShieldSiteId(entry.key.toString())] = groupValues;
        }
      }
      if (users.isNotEmpty) {
        groups[kGlobalUserShieldSiteId] = {
          ...users,
          ...?groups[kGlobalUserShieldSiteId],
        }.toList()
          ..sort();
      }
      if (name.isEmpty && fallbackName == null) {
        return DanmuShieldPreset(
          name: "__current__",
          keywords: keywords,
          users: users,
          userGroups: groups,
        );
      }
      if (name.isEmpty) {
        return null;
      }
      return DanmuShieldPreset(
        name: name,
        keywords: keywords,
        users: users,
        userGroups: groups,
      );
    }

    if (decoded is Map) {
      final parsedCurrent = parsePreset(decoded["current"]);
      if (parsedCurrent != null) {
        currentPreset = parsedCurrent;
      }
      final rawPresets = decoded["presets"];
      if (rawPresets is List) {
        for (final rawPreset in rawPresets) {
          final preset = parsePreset(rawPreset);
          if (preset == null || preset.name == "__current__") {
            continue;
          }
          presets.add(preset);
        }
      }
    } else if (decoded is List) {
      for (final rawPreset in decoded) {
        final preset = parsePreset(rawPreset);
        if (preset == null || preset.name == "__current__") {
          continue;
        }
        presets.add(preset);
      }
    } else {
      throw const FormatException("Invalid shield preset payload");
    }

    for (final preset in presets) {
      await LocalStorageService.instance.shieldPresetBox.put(
        preset.name,
        jsonEncode(preset.toJson()),
      );
    }
    _loadShieldPresetList();

    if (!applyCurrent || currentPreset == null) {
      return;
    }
    await clearShieldList();
    for (final keyword in currentPreset.keywords) {
      addShieldList(keyword);
    }
    final groups = currentPreset.userGroups.isNotEmpty
        ? currentPreset.userGroups
        : {
            if (currentPreset.users.isNotEmpty)
              kGlobalUserShieldSiteId: currentPreset.users,
          };
    for (final entry in groups.entries) {
      for (final user in entry.value) {
        addUserShieldList(user, siteId: entry.key);
      }
    }
  }

  Map<String, String>? getLastLiveRoom() {
    final rawValue = LocalStorageService.instance.getValue(
      LocalStorageService.kLastLiveRoom,
      "",
    );
    if (rawValue.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(rawValue);
      if (decoded is! Map) {
        return null;
      }
      final siteId = decoded["siteId"]?.toString().trim() ?? "";
      final roomId = decoded["roomId"]?.toString().trim() ?? "";
      if (siteId.isEmpty ||
          roomId.isEmpty ||
          !Sites.allSites.containsKey(siteId)) {
        return null;
      }
      return {
        "siteId": siteId,
        "roomId": roomId,
      };
    } catch (e) {
      Log.d("读取上次直播间失败: $e");
      return null;
    }
  }

  Future<void> saveLastLiveRoom({
    required String siteId,
    required String roomId,
    bool resumePending = false,
  }) async {
    final safeSiteId = siteId.trim();
    final safeRoomId = roomId.trim();
    if (safeSiteId.isEmpty ||
        safeRoomId.isEmpty ||
        !Sites.allSites.containsKey(safeSiteId)) {
      return clearLastLiveRoom();
    }
    await LocalStorageService.instance.setValue(
      LocalStorageService.kLastLiveRoom,
      jsonEncode({
        "siteId": safeSiteId,
        "roomId": safeRoomId,
        "savedAt": DateTime.now().toIso8601String(),
      }),
    );
    await LocalStorageService.instance.setValue(
      LocalStorageService.kLastLiveRoomResumePending,
      resumePending,
    );
  }

  Future<void> clearLastLiveRoom() async {
    await LocalStorageService.instance
        .removeValue(LocalStorageService.kLastLiveRoom);
    await LocalStorageService.instance.setValue(
      LocalStorageService.kLastLiveRoomResumePending,
      false,
    );
  }

  Future<void> setLastLiveRoomResumePending(bool value) {
    return LocalStorageService.instance.setValue(
      LocalStorageService.kLastLiveRoomResumePending,
      value,
    );
  }

  Future<Map<String, String>?> consumePendingLastLiveRoom({
    bool restore = true,
  }) async {
    final pending = LocalStorageService.instance.getValue(
      LocalStorageService.kLastLiveRoomResumePending,
      false,
    );
    if (!pending) {
      return null;
    }
    await setLastLiveRoomResumePending(false);
    if (!restore) {
      return null;
    }
    return getLastLiveRoom();
  }

  void setScaleMode(int value) {
    scaleMode.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kPlayerScaleMode,
      value,
    );
  }

  /// The preferred layout for Douyin streams that contain two composited
  /// views. The automatic mode remains the default for existing installs.
  var dualScreenLayoutMode = LivePlayerLayoutMode.defaultMode.obs;

  /// Alias for player-facing callers that use the longer setting name.
  Rx<LivePlayerLayoutMode> get playerDualScreenLayoutMode =>
      dualScreenLayoutMode;

  void setDualScreenLayoutMode(LivePlayerLayoutMode mode) {
    dualScreenLayoutMode.value = mode;
    LocalStorageService.instance.setValue(
      LocalStorageService.kPlayerDualScreenLayoutMode,
      LivePlayerLayoutMode.values.indexOf(mode),
    );
  }

  void setPlayerDualScreenLayoutMode(LivePlayerLayoutMode mode) {
    setDualScreenLayoutMode(mode);
  }

  RxList<String> siteSort = RxList<String>();
  RxSet<String> hiddenSiteIds = <String>{}.obs;
  void setSiteSort(List<String> e) {
    siteSort.value = _normalizeSiteSort(e);
    LocalStorageService.instance.setValue(
      LocalStorageService.kSiteSort,
      siteSort.join(","),
    );
    final normalizedHidden = _normalizeHiddenSiteIds(hiddenSiteIds);
    if (normalizedHidden.length != hiddenSiteIds.length ||
        !normalizedHidden.containsAll(hiddenSiteIds)) {
      _replaceHiddenSiteIds(normalizedHidden);
      _saveHiddenSiteIds();
    }
  }

  final iosNativeTabs = false.obs;

  void setIosNativeTabs(bool enabled) {
    iosNativeTabs.value = enabled;
    LocalStorageService.instance
        .setValue(LocalStorageService.kIosNativeTabs, enabled);
  }

  RxList<String> homeSort = RxList<String>();
  void setHomeSort(List<String> e) {
    homeSort.value = e;
    LocalStorageService.instance.setValue(
      LocalStorageService.kHomeSort,
      homeSort.join(","),
    );
  }

  RxList<String> liveRoomTabSort = RxList<String>();
  void setLiveRoomTabSort(List<String> e) {
    final keys = Constant.allLiveRoomTabs.keys.toList();
    final value = e.where((item) => keys.contains(item)).toList();
    for (final key in keys) {
      if (!value.contains(key)) {
        value.add(key);
      }
    }
    liveRoomTabSort.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kLiveRoomTabSort,
      liveRoomTabSort.join(","),
    );
  }

  RxList<String> liveRoomQuickAccessSort = RxList<String>();
  RxSet<String> liveRoomQuickAccessEnabled = <String>{}.obs;

  void setLiveRoomQuickAccessSort(List<String> e) {
    final keys = Constant.allLiveRoomQuickAccess.keys.toList();
    final value = e.where((item) => keys.contains(item)).toList();
    for (final key in keys) {
      if (!value.contains(key)) {
        value.add(key);
      }
    }
    liveRoomQuickAccessSort.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kLiveRoomQuickAccessSort,
      liveRoomQuickAccessSort.join(","),
    );
  }

  void setLiveRoomQuickAccessEnabled(String key, bool enabled) {
    if (!Constant.allLiveRoomQuickAccess.containsKey(key)) {
      return;
    }
    if (enabled) {
      liveRoomQuickAccessEnabled.add(key);
    } else {
      liveRoomQuickAccessEnabled.remove(key);
    }
    liveRoomQuickAccessEnabled.refresh();
    LocalStorageService.instance.setValue(
      LocalStorageService.kLiveRoomQuickAccessEnabled,
      liveRoomQuickAccessEnabled.join(","),
    );
  }

  int _normalizeLiveRoomShortcut(int value) {
    return liveRoomShortcutOptions.containsKey(value)
        ? value
        : kShortcutDisabled;
  }

  Map<RxInt, String> get _liveRoomShortcutAssignments => {
        liveRoomShortcutFullScreen: "切换全屏",
        liveRoomShortcutDanmaku: "显示/隐藏弹幕",
        liveRoomShortcutMute: "静音/取消静音",
        liveRoomShortcutRefresh: "刷新直播间",
        liveRoomShortcutToggleChat: "收起/展开聊天区",
        liveRoomShortcutVolumeUp: "调高音量",
        liveRoomShortcutVolumeDown: "调低音量",
      };

  void _setLiveRoomShortcut({
    required int value,
    required RxInt target,
    required String storageKey,
  }) {
    final normalized = _normalizeLiveRoomShortcut(value);
    if (normalized != kShortcutDisabled) {
      for (final entry in _liveRoomShortcutAssignments.entries) {
        if (entry.key != target && entry.key.value == normalized) {
          SmartDialog.showToast("该按键已用于${entry.value}");
          return;
        }
      }
    }
    target.value = normalized;
    LocalStorageService.instance.setValue(storageKey, normalized);
  }

  var liveRoomShortcutFullScreen = LogicalKeyboardKey.keyF.keyId.obs;
  void setLiveRoomShortcutFullScreen(int value) {
    _setLiveRoomShortcut(
      value: value,
      target: liveRoomShortcutFullScreen,
      storageKey: LocalStorageService.kLiveRoomShortcutFullScreen,
    );
  }

  var liveRoomShortcutDanmaku = LogicalKeyboardKey.keyD.keyId.obs;
  void setLiveRoomShortcutDanmaku(int value) {
    _setLiveRoomShortcut(
      value: value,
      target: liveRoomShortcutDanmaku,
      storageKey: LocalStorageService.kLiveRoomShortcutDanmaku,
    );
  }

  var liveRoomShortcutMute = LogicalKeyboardKey.keyM.keyId.obs;
  void setLiveRoomShortcutMute(int value) {
    _setLiveRoomShortcut(
      value: value,
      target: liveRoomShortcutMute,
      storageKey: LocalStorageService.kLiveRoomShortcutMute,
    );
  }

  var liveRoomShortcutRefresh = LogicalKeyboardKey.keyR.keyId.obs;
  void setLiveRoomShortcutRefresh(int value) {
    _setLiveRoomShortcut(
      value: value,
      target: liveRoomShortcutRefresh,
      storageKey: LocalStorageService.kLiveRoomShortcutRefresh,
    );
  }

  var liveRoomShortcutToggleChat = LogicalKeyboardKey.keyC.keyId.obs;
  void setLiveRoomShortcutToggleChat(int value) {
    _setLiveRoomShortcut(
      value: value,
      target: liveRoomShortcutToggleChat,
      storageKey: LocalStorageService.kLiveRoomShortcutToggleChat,
    );
  }

  var liveRoomShortcutVolumeUp = LogicalKeyboardKey.arrowUp.keyId.obs;
  void setLiveRoomShortcutVolumeUp(int value) {
    _setLiveRoomShortcut(
      value: value,
      target: liveRoomShortcutVolumeUp,
      storageKey: LocalStorageService.kLiveRoomShortcutVolumeUp,
    );
  }

  var liveRoomShortcutVolumeDown = LogicalKeyboardKey.arrowDown.keyId.obs;
  void setLiveRoomShortcutVolumeDown(int value) {
    _setLiveRoomShortcut(
      value: value,
      target: liveRoomShortcutVolumeDown,
      storageKey: LocalStorageService.kLiveRoomShortcutVolumeDown,
    );
  }

  var lastSearchSiteId = Constant.kBiliBili.obs;
  void setLastSearchSiteId(String siteId) {
    if (!Sites.allSites.containsKey(siteId)) {
      return;
    }
    lastSearchSiteId.value = siteId;
    LocalStorageService.instance.setValue(
      LocalStorageService.kLastSearchSiteId,
      siteId,
    );
  }

  var followGroupMode = "liveStatus".obs;
  var followSelectedGroupId = "all".obs;
  var followDisplayStyle = "default".obs;
  var followOnlyLive = false.obs;
  var followRefreshOnEnter = false.obs;
  var followShowLiveCover = false.obs;
  var followShowSpecialFollow = false.obs;

  String _normalizeFollowDisplayStyle(String value) {
    if (followDisplayStyleOptions.contains(value)) {
      return value;
    }
    return "default";
  }

  void setFollowGroupSelection({
    required String mode,
    required String groupId,
  }) {
    followGroupMode.value = mode;
    followSelectedGroupId.value = groupId;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowGroupMode,
      mode,
    );
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowSelectedGroupId,
      groupId,
    );
  }

  void setFollowDisplayStyle(String value) {
    final normalized = _normalizeFollowDisplayStyle(value);
    followDisplayStyle.value = normalized;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowDisplayStyle,
      normalized,
    );
  }

  void setFollowOnlyLive(bool value) {
    followOnlyLive.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowOnlyLive,
      value,
    );
  }

  void setFollowRefreshOnEnter(bool value) {
    followRefreshOnEnter.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowRefreshOnEnter,
      value,
    );
  }

  void setFollowShowLiveCover(bool value) {
    followShowLiveCover.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowShowLiveCover,
      value,
    );
  }

  void setFollowShowSpecialFollow(bool value) {
    followShowSpecialFollow.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowShowSpecialFollow,
      value,
    );
  }

  var rememberWindowPlacement = false.obs;
  void setRememberWindowPlacement(bool value) {
    rememberWindowPlacement.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kRememberWindowPlacement,
      value,
    );
  }

  var multiRoomGap = kMultiRoomDefaultGap.obs;
  int get effectiveMultiRoomGap => _normalizeMultiRoomGap(multiRoomGap.value);
  void setMultiRoomGap(int value) {
    final normalized = _normalizeMultiRoomGap(value);
    multiRoomGap.value = normalized;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMultiRoomGap,
      normalized,
    );
  }

  int _normalizeMultiRoomGap(int value) {
    return value.clamp(kMultiRoomMinGap, kMultiRoomMaxGap).toInt();
  }

  final desktopMultiRoomMode = Rxn<DesktopMultiRoomMode>();

  Future<void> setDesktopMultiRoomMode(DesktopMultiRoomMode mode) async {
    await LocalStorageService.instance.setValue(
      LocalStorageService.kDesktopMultiRoomMode,
      mode.name,
    );
    desktopMultiRoomMode.value = mode;
  }

  var multiRoomCollapseChat = true.obs;
  void setMultiRoomCollapseChat(bool value) {
    multiRoomCollapseChat.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMultiRoomCollapseChat,
      value,
    );
  }

  var multiRoomShowChatPanel = false.obs;
  void setMultiRoomShowChatPanel(bool value) {
    multiRoomShowChatPanel.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMultiRoomShowChatPanel,
      value,
    );
  }

  /// 低内存自动降级（多开）：内存压力大时暂停非活跃格子弹幕/降画质。
  var multiRoomLowMemoryDegrade = true.obs;
  void setMultiRoomLowMemoryDegrade(bool value) {
    multiRoomLowMemoryDegrade.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMultiRoomLowMemoryDegrade,
      value,
    );
  }

  /// 多开音频策略：开启时同一时间只允许一个直播间出声。
  var multiRoomSingleAudio = true.obs;
  void setMultiRoomSingleAudio(bool value) {
    multiRoomSingleAudio.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMultiRoomSingleAudio,
      value,
    );
  }

  /// 根据缓冲、内存和解码负载自动降低/恢复多开画质。
  var multiRoomAdaptiveQuality = true.obs;
  void setMultiRoomAdaptiveQuality(bool value) {
    multiRoomAdaptiveQuality.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kMultiRoomAdaptiveQuality,
      value,
    );
  }

  /// 全屏播放是否强制横屏。默认关闭并跟随视频方向；iPad 竖屏时
  /// 状态栏可能无法可靠隐藏，用户仍可手动开启强制横屏。
  var fullScreenForceLandscape = false.obs;
  void setFullScreenForceLandscape(bool value) {
    fullScreenForceLandscape.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFullScreenForceLandscape,
      value,
    );
  }

  Future<void> setDesktopWindowPlacement({
    required Rect bounds,
    required bool maximized,
  }) async {
    await LocalStorageService.instance.setValue(
      LocalStorageService.kDesktopWindowBounds,
      jsonEncode({
        "left": bounds.left,
        "top": bounds.top,
        "width": bounds.width,
        "height": bounds.height,
      }),
    );
    await LocalStorageService.instance.setValue(
      LocalStorageService.kDesktopWindowMaximized,
      maximized,
    );
  }

  Rect? getDesktopWindowBounds() {
    final raw = LocalStorageService.instance.getValue(
      LocalStorageService.kDesktopWindowBounds,
      "",
    );
    if (raw.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final left = (decoded["left"] as num?)?.toDouble();
      final top = (decoded["top"] as num?)?.toDouble();
      final width = (decoded["width"] as num?)?.toDouble();
      final height = (decoded["height"] as num?)?.toDouble();
      if (left == null || top == null || width == null || height == null) {
        return null;
      }
      if (width < 280 || height < 280) {
        return null;
      }
      return Rect.fromLTWH(left, top, width, height);
    } catch (e) {
      Log.logPrint(e);
      return null;
    }
  }

  bool get desktopWindowMaximized => LocalStorageService.instance.getValue(
        LocalStorageService.kDesktopWindowMaximized,
        false,
      );

  Rx<double> playerVolume = 100.0.obs;
  void setPlayerVolume(double value) {
    playerVolume.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kPlayerVolume,
      value,
    );
  }

  var playerGestureControlEnable = true.obs;
  void setPlayerGestureControlEnable(bool value) {
    playerGestureControlEnable.value = value;
    LocalStorageService.instance.setValue(
      LocalStorageService.kPlayerGestureControlEnable,
      value,
    );
  }

  var pipHideDanmu = true.obs;
  void setPIPHideDanmu(bool e) {
    pipHideDanmu.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kPIPHideDanmu, e);
  }

  var superChatSortDesc = false.obs;
  void setSuperChatSortDesc(bool e) {
    superChatSortDesc.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kSuperChatSortDesc, e);
  }

  var liveEventFlowEnable = false.obs;
  void setLiveEventFlowEnable(bool e) {
    liveEventFlowEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kLiveEventFlowEnable, e);
  }

  var liveEventFlowLimit = kLiveEventFlowDefaultLimit.obs;
  void setLiveEventFlowLimit(int e) {
    final value = _normalizeLiveEventFlowLimit(e);
    liveEventFlowLimit.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kLiveEventFlowLimit, value);
  }

  int _normalizeLiveEventFlowLimit(int value) {
    return value.clamp(kLiveEventFlowMinLimit, kLiveEventFlowMaxLimit).toInt();
  }

  var liveEventFlowOverlayEnable = true.obs;
  void setLiveEventFlowOverlayEnable(bool e) {
    liveEventFlowOverlayEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kLiveEventFlowOverlayEnable, e);
  }

  var liveEventFlowWindowSeconds = kLiveEventFlowDefaultWindowSeconds.obs;
  int get effectiveLiveEventFlowWindowSeconds =>
      _normalizeLiveEventFlowWindowSeconds(liveEventFlowWindowSeconds.value);
  void setLiveEventFlowWindowSeconds(int e) {
    final value = _normalizeLiveEventFlowWindowSeconds(e);
    liveEventFlowWindowSeconds.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kLiveEventFlowWindowSeconds, value);
  }

  int _normalizeLiveEventFlowWindowSeconds(int value) {
    return value
        .clamp(kLiveEventFlowMinWindowSeconds, kLiveEventFlowMaxWindowSeconds)
        .toInt();
  }

  var liveEventFlowDisplaySeconds = kLiveEventFlowDefaultDisplaySeconds.obs;
  int get effectiveLiveEventFlowDisplaySeconds =>
      _normalizeLiveEventFlowDisplaySeconds(liveEventFlowDisplaySeconds.value);
  void setLiveEventFlowDisplaySeconds(int e) {
    final value = _normalizeLiveEventFlowDisplaySeconds(e);
    liveEventFlowDisplaySeconds.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kLiveEventFlowDisplaySeconds, value);
  }

  int _normalizeLiveEventFlowDisplaySeconds(int value) {
    return value
        .clamp(kLiveEventFlowMinDisplaySeconds, kLiveEventFlowMaxDisplaySeconds)
        .toInt();
  }

  var liveEventFlowMinCount = kLiveEventFlowDefaultMinCount.obs;
  int get effectiveLiveEventFlowMinCount =>
      _normalizeLiveEventFlowMinCount(liveEventFlowMinCount.value);
  void setLiveEventFlowMinCount(int e) {
    final value = _normalizeLiveEventFlowMinCount(e);
    liveEventFlowMinCount.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kLiveEventFlowMinCount, value);
  }

  int _normalizeLiveEventFlowMinCount(int value) {
    return value.clamp(kLiveEventFlowMinCount, kLiveEventFlowMaxCount).toInt();
  }

  var danmuDedupeEnable = false.obs;
  void setDanmuDedupeEnable(bool e) {
    danmuDedupeEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuDedupeEnable, e);
  }

  var danmuDedupeMode = kDanmuDedupeModeUser.obs;
  bool get danmuDedupeStrictMode =>
      danmuDedupeMode.value == kDanmuDedupeModeStrict;
  int get danmuDedupeWindowMin =>
      danmuDedupeStrictMode ? kDanmuDedupeStrictMinWindow : 1;
  int get effectiveDanmuDedupeWindow =>
      _normalizeDanmuDedupeWindow(danmuDedupeWindow.value);

  void setDanmuDedupeMode(int e) {
    final value = _normalizeDanmuDedupeMode(e);
    danmuDedupeMode.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuDedupeMode, value);
    if (value == kDanmuDedupeModeStrict) {
      setDanmuDedupeEnable(true);
      setDanmuDedupeWindow(kDanmuDedupeDefaultWindow);
    }
  }

  int _normalizeDanmuDedupeMode(int value) {
    return value == kDanmuDedupeModeStrict
        ? kDanmuDedupeModeStrict
        : kDanmuDedupeModeUser;
  }

  int _normalizeDanmuDedupeWindow(int value) {
    return value.clamp(danmuDedupeWindowMin, kDanmuDedupeMaxWindow).toInt();
  }

  var danmuDedupeWindow = kDanmuDedupeDefaultWindow.obs;
  void setDanmuDedupeWindow(int e) {
    final value = _normalizeDanmuDedupeWindow(e);
    danmuDedupeWindow.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuDedupeWindow, value);
  }

  var danmuDedupeStep = 2.obs;
  void setDanmuDedupeStep(int e) {
    final value = e.clamp(1, 20).toInt();
    danmuDedupeStep.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuDedupeStep, value);
  }

  var styleColor = 0xff3498db.obs;
  void setStyleColor(int e) {
    styleColor.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kStyleColor, e);
  }

  var isDynamic = false.obs;
  void setIsDynamic(bool e) {
    isDynamic.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kIsDynamic, e);
  }

  var danmuTopMargin = 0.0.obs;
  void setDanmuTopMargin(double e) {
    danmuTopMargin.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuTopMargin, e);
  }

  var danmuBottomMargin = 0.0.obs;
  void setDanmuBottomMargin(double e) {
    danmuBottomMargin.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDanmuBottomMargin, e);
  }

  var bilibiliLoginTip = true.obs;
  void setBiliBiliLoginTip(bool e) {
    bilibiliLoginTip.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kBilibiliLoginTip, e);
  }

  var logEnable = false.obs;
  void setLogEnable(bool e) {
    logEnable.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kLogEnable, e);
  }

  var customPlayerOutput = false.obs;
  void setCustomPlayerOutput(bool e) {
    customPlayerOutput.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kCustomPlayerOutput, e);
  }

  var videoOutputDriver = "".obs;
  void setVideoOutputDriver(String e) {
    videoOutputDriver.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kVideoOutputDriver, e);
  }

  var audioOutputDriver = "".obs;
  void setAudioOutputDriver(String e) {
    audioOutputDriver.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kAudioOutputDriver, e);
  }

  var videoHardwareDecoder = "".obs;
  void setVideoHardwareDecoder(String e) {
    videoHardwareDecoder.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kVideoHardwareDecoder, e);
  }

  var mpvProfile = "balanced".obs;
  void setMpvProfile(String e) {
    mpvProfile.value = e;
    LocalStorageService.instance.setValue(LocalStorageService.kMpvProfile, e);
  }

  var mpvLiveLatencyMode = "auto".obs;
  void setMpvLiveLatencyMode(String e) {
    mpvLiveLatencyMode.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kMpvLiveLatencyMode, e);
  }

  var mpvAdvancedOptions = "".obs;
  void setMpvAdvancedOptions(String e) {
    mpvAdvancedOptions.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kMpvAdvancedOptions, e);
  }

  var importedMpvConfPath = "".obs;
  void setImportedMpvConfPath(String e) {
    importedMpvConfPath.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kImportedMpvConfPath, e);
  }

  var autoUpdateFollowEnable = false.obs;
  void setAutoUpdateFollowEnable(bool e) {
    autoUpdateFollowEnable.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kAutoUpdateFollowEnable, e);
  }

  /// 鸿蒙后台特别关注检查。默认关闭：系统最小间隔约 2 小时且会增加耗电。
  var ohosBackgroundFollowCheck = false.obs;
  void setOhosBackgroundFollowCheck(bool e) {
    ohosBackgroundFollowCheck.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kOhosBackgroundFollowCheck, e);
    if (e) {
      unawaited(OhosFollowWidgetService.startBackgroundCheck());
    } else {
      unawaited(OhosFollowWidgetService.stopBackgroundCheck());
    }
  }

  var autoUpdateFollowDuration = 10.obs;
  void setAutoUpdateFollowDuration(int e) {
    autoUpdateFollowDuration.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kUpdateFollowDuration, e);
  }

  var updateFollowThreadCount = 0.obs;
  int get effectiveUpdateFollowThreadCount =>
      _normalizeUpdateFollowThreadCount(updateFollowThreadCount.value);
  int _normalizeUpdateFollowThreadCount(int value) {
    return value.clamp(0, 8).toInt();
  }

  void setUpdateFollowThreadCount(int e) {
    final value = _normalizeUpdateFollowThreadCount(e);
    updateFollowThreadCount.value = value;
    LocalStorageService.instance
        .setValue(LocalStorageService.kUpdateFollowThreadCount, value);
  }

  static const int kFollowPageSizeDefault = 200;
  static const int kFollowPageSizeMin = 2;
  var followPageSize = kFollowPageSizeDefault.obs;
  int _normalizeFollowPageSize(int value) {
    return value.clamp(kFollowPageSizeMin, 400).toInt();
  }

  void setFollowPageSize(int value) {
    final normalized = _normalizeFollowPageSize(value);
    followPageSize.value = normalized;
    LocalStorageService.instance.setValue(
      LocalStorageService.kFollowPageSize,
      normalized,
    );
  }

  var playerForceHttps = false.obs;
  void setPlayerForceHttps(bool e) {
    playerForceHttps.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kPlayerForceHttps, e);
  }

  /// 自动选择最快线路：获取多线路后测 TCP 延迟，选最低的播放。
  var autoSelectFastestLine = true.obs;
  void setAutoSelectFastestLine(bool e) {
    autoSelectFastestLine.value = e;
    LocalStorageService.instance
        .setValue(LocalStorageService.kAutoSelectFastestLine, e);
  }
}
