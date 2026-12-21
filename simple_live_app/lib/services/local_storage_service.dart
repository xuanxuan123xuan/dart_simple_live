import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/log.dart';

class LocalStorageService extends GetxService {
  static LocalStorageService get instance => Get.find<LocalStorageService>();

  static const String kFirstRun = "FirstRun";
  static const String kPlayerDualScreenLayoutMode = "PlayerDualScreenLayoutMode";
  static const String kPlayerScaleMode = "ScaleMode";
  static const String kSiteSort = "SiteSort";
  static const String kHiddenSiteIds = "HiddenSiteIds";
  static const String kHomeSort = "HomeSort";
  static const String kLiveRoomTabSort = "LiveRoomTabSort";
  static const String kLiveRoomQuickAccessSort = "LiveRoomQuickAccessSort";
  static const String kLiveRoomQuickAccessEnabled =
      "LiveRoomQuickAccessEnabled";
  static const String kLiveRoomShortcutFullScreen =
      "LiveRoomShortcutFullScreen";
  static const String kLiveRoomShortcutDanmaku = "LiveRoomShortcutDanmaku";
  static const String kLiveRoomShortcutMute = "LiveRoomShortcutMute";
  static const String kLiveRoomShortcutRefresh = "LiveRoomShortcutRefresh";
  static const String kLiveRoomShortcutToggleChat =
      "LiveRoomShortcutToggleChat";
  static const String kLiveRoomShortcutVolumeUp = "LiveRoomShortcutVolumeUp";
  static const String kLiveRoomShortcutVolumeDown =
      "LiveRoomShortcutVolumeDown";
  static const String kLiveRoomHoldPreviewAudio = "LiveRoomHoldPreviewAudio";
  static const String kLastSearchSiteId = "LastSearchSiteId";
  static const String kFollowGroupMode = "FollowGroupMode";
  static const String kFollowSelectedGroupId = "FollowSelectedGroupId";
  static const String kFollowDisplayStyle = "FollowDisplayStyle";
  static const String kFollowOnlyLive = "FollowOnlyLive";
  static const String kFollowRefreshOnEnter = "FollowRefreshOnEnter";
  static const String kFollowShowLiveCover = "FollowShowLiveCover";
  static const String kFollowShowSpecialFollow = "FollowShowSpecialFollow";
  static const String kRememberWindowPlacement = "RememberWindowPlacement";
  static const String kDesktopWindowBounds = "DesktopWindowBounds";
  static const String kDesktopWindowMaximized = "DesktopWindowMaximized";
  static const String kMultiRoomGap = "MultiRoomGap";
  static const String kMultiRoomCollapseChat = "MultiRoomCollapseChat";
  static const String kMultiRoomShowChatPanel = "MultiRoomShowChatPanel";
  static const String kMultiRoomLowMemoryDegrade = "MultiRoomLowMemoryDegrade";
  static const String kMultiRoomSingleAudio = "MultiRoomSingleAudio";
  static const String kMultiRoomAdaptiveQuality = "MultiRoomAdaptiveQuality";
  static const String kFullScreenForceLandscape = "FullScreenForceLandscape";
  static const String kAutoSelectFastestLine = "AutoSelectFastestLine";
  static const String kRoomQualityMemory = "RoomQualityMemory";
  static const String kMultiRoomLayout = "MultiRoomLayout";
  static const String kThemeMode = "ThemeMode";
  static const String kGlassMode = "GlassMode";
  // Source-level alias for callers that prefer the complete setting name.
  // Both names intentionally point to the same stable Hive key.
  static const String kAppGlassMode = kGlassMode;
  static const String kAppIconVariant = "AppIconVariant";
  static const String kDebugModeKey = "DebugMode";
  static const String kDanmuSize = "DanmuSize";
  static const String kDanmuSpeed = "DanmuSpeed";
  static const String kDanmuArea = "DanmuArea";
  static const String kDanmuLineCount = "DanmuLineCount";
  static const String kDanmuDensity = "DanmuDensity";
  static const String kDanmuMaxPerSecond = "DanmuMaxPerSecond";
  static const String kDanmuMaxVisible = "DanmuMaxVisible";
  static const String kDanmuDelay = "DanmuDelay";
  static const String kDanmuOpacity = "DanmuOpacity";
  static const String kDanmuStrokeWidth = "DanmuStrokeWidth";
  static const String kDanmuHideScroll = "DanmuHideScroll";
  static const String kDanmuHideBottom = "DanmuHideBottom";
  static const String kDanmuHideTop = "DanmuHideTop";
  static const String kDanmuTopMargin = "DanmuTopMargin";
  static const String kDanmuBottomMargin = "DanmuBottomMargin";
  static const String kDanmuEnable = "DanmuEnable";
  static const String kDanmuRenderEmoji = "DanmuRenderEmoji";
  static const String kDanmuShieldEnable = "DanmuShieldEnable";
  static const String kDanmuKeywordShieldEnable = "DanmuKeywordShieldEnable";
  static const String kDanmuUserShieldEnable = "DanmuUserShieldEnable";
  static const String kDanmuFontWeight = "DanmuFontWeight";
  static const String kContributionRankEnable = "ContributionRankEnable";
  static const String kHardwareDecode = "HardwareDecode";
  static const String kIosOriginalQualityPowerSaving =
      "IosOriginalQualityPowerSaving";
  static const String kChatTextSize = "ChatTextSize";
  static const String kChatTextGap = "ChatTextGap";
  static const String kChatBubbleStyle = "ChatBubbleStyle";
  static const String kQualityLevel = "QualityLevel";
  static const String kQualityLevelCellular = "QualityLevelCellular";
  static const String kOhosAutoQualityDegrade = "OhosAutoQualityDegrade";
  static const String kOhosNetworkFluctuationNotice =
      "OhosNetworkFluctuationNotice";
  static const String kOhosPlaybackProfile = "OhosPlaybackProfile";
  static const String kAutoExitEnable = "AutoExitEnable";
  static const String kAutoExitDuration = "AutoExitDuration";
  static const String kRoomAutoExitDuration = "RoomAutoExitDuration";
  static const String kPlayerCompatMode = "PlayerCompatMode";
  static const String kPlayerAutoPause = "PlayerAutoPause";
  static const String kAllowBackgroundPlayback = "AllowBackgroundPlayback";
  static const String kPlayerBufferSize = "PlayerBufferSize";
  static const String kPlayerForceHttps = "PlayerForceHttps";
  static const String kPlayerGestureControlEnable =
      "PlayerGestureControlEnable";
  static const String kAutoSwitchNextOnLiveEnd = "AutoSwitchNextOnLiveEnd";
  static const String kAutoSwitchNextOnPlaybackFailure =
      "AutoSwitchNextOnPlaybackFailure";
  static const String kAutoFullScreen = "AutoFullScreen";
  static const String kAutoPipOnExit = "AutoPipOnExit";
  static const String kPlayerShowSuperChat = "PlayerShowSuperChat";
  static const String kPlayerShowPlayUrl = "PlayerShowPlayUrl";
  static const String kLiveEventFlowEnable = "LiveEventFlowEnable";
  static const String kLiveEventFlowLimit = "LiveEventFlowLimit";
  static const String kLiveEventFlowOverlayEnable =
      "LiveEventFlowOverlayEnable";
  static const String kLiveEventFlowWindowSeconds =
      "LiveEventFlowWindowSeconds";
  static const String kLiveEventFlowDisplaySeconds =
      "LiveEventFlowDisplaySeconds";
  static const String kLiveEventFlowMinCount = "LiveEventFlowMinCount";
  static const String kPlayerVolume = "PlayerVolume";
  static const String kPIPHideDanmu = "PIPHideDanmu";
  static const String kPIPHideDanmuDefaultMigrated =
      "PIPHideDanmuDefaultMigrated";
  static const String kSuperChatSortDesc = "SuperChatSortDesc";
  static const String kDanmuDedupeEnable = "DanmuDedupeEnable";
  static const String kDanmuDedupeMode = "DanmuDedupeMode";
  static const String kDanmuDedupeWindow = "DanmuDedupeWindow";
  static const String kDanmuDedupeStep = "DanmuDedupeStep";
  static const String kBilibiliCookie = "BilibiliCookie";
  static const String kDouyuCookie = "DouyuCookie";
  static const String kDouyinCookie = "DouyinCookie";
  static const String kXiaohongshuCookie = "XiaohongshuCookie";
  static const String kKuaishouCookie = "KuaishouCookie";
  static const String kHuyaCookie = "HuyaCookie";
  static const String kHuyaCookieExpiresAt = "HuyaCookieExpiresAt";
  static const String kKuaishouKww = "KuaishouKww";
  static const String kKuaishouCookieExpiresAt = "KuaishouCookieExpiresAt";
  static const String kKuaishouSecondaryCookie = "KuaishouSecondaryCookie";
  static const String kKuaishouSecondaryKww = "KuaishouSecondaryKww";
  static const String kKuaishouSecondaryCookieExpiresAt =
      "KuaishouSecondaryCookieExpiresAt";
  static const String kKuaishouAccountPoolState = "KuaishouAccountPoolState";
  static const String kKuaishouCategorySnapshot = "KuaishouCategorySnapshotV1";
  static const String kXiaohongshuCategorySnapshot =
      "XiaohongshuCategorySnapshotV1";
  static const String kMobileTopExtraInset = "MobileTopExtraInset";
  static const String kMobileBottomExtraInset = "MobileBottomExtraInset";
  static const String kFollowStatusSnapshot = "FollowStatusSnapshot";
  static const String kKuaishouAnonymousLoginRecommendationShown =
      "KuaishouAnonymousLoginRecommendationShownV1";
  static const String kStyleColor = "kStyleColor";
  static const String kIsDynamic = "kIsDynamic";
  static const String kBilibiliLoginTip = "BilibiliLoginTip";
  static const String kLogEnable = "LogEnable";
  static const String kCustomPlayerOutput = "CustomPlayerOutput";
  static const String kVideoOutputDriver = "VideoOutputDriver";
  static const String kVideoHardwareDecoder = "VideoHardwareDecoder";
  static const String kAudioOutputDriver = "AudioOutputDriver";
  static const String kMpvProfile = "MpvProfile";
  static const String kMpvLiveLatencyMode = "MpvLiveLatencyMode";
  static const String kMpvAdvancedOptions = "MpvAdvancedOptions";
  static const String kImportedMpvConfPath = "ImportedMpvConfPath";
  static const String kAutoUpdateFollowEnable = "AutoUpdateFollowEnable";

  /// 鸿蒙后台特别关注检查开关（默认关闭，开启会增加耗电）。
  static const String kOhosBackgroundFollowCheck = "OhosBackgroundFollowCheck";
  static const String kUpdateFollowDuration = "AutoUpdateFollowDuration";
  static const String kUpdateFollowThreadCount = "UpdateFollowThreadCount";
  static const String kFollowPageSize = "FollowPageSize";
  static const String kFollowRefreshTaskState = "FollowRefreshTaskState";
  static const String kFollowRefreshTaskTargets = "FollowRefreshTaskTargets";
  static const String kUserRemarks = "UserRemarks";
  static const String kLastLiveRoom = "LastLiveRoom";
  static const String kLastLiveRoomResumePending = "LastLiveRoomResumePending";
  static const String kWebDAVUri = "WebDAVUri";
  static const String kWebDAVUser = "WebDAVUser";
  static const String kWebDAVPassword = "kWebDAVPassword";
  static const String kWebDAVLastUploadTime = "kWebDAVLastUploadTime";
  static const String kWebDAVLastRecoverTime = "kWebDAVLastRecoverTime";
  static const String kSyncServerUrl = "SyncServerUrl";
  static const String kSyncProxyUrl = "SyncProxyUrl";
  late Box settingsBox;
  late Box<String> shieldBox;
  late Box<String> shieldPresetBox;

  Future init() async {
    const settingsBoxName = "LocalStorage";
    final hadSettingsBox =
        Hive.isBoxOpen(settingsBoxName) || await Hive.boxExists(settingsBoxName);
    settingsBox = await Hive.openBox(settingsBoxName);
    // 已有设置箱即使为空，也应沿用旧版默认值。
    if (!hadSettingsBox && settingsBox.isEmpty) {
      await settingsBox.putAll(const {
        kDanmuDensity: 30,
        kDanmuMaxPerSecond: 6,
        kDanmuMaxVisible: 24,
        kDanmuArea: 0.3,
        kDanmuLineCount: 4,
        kDanmuDedupeEnable: true,
      });
    }
    shieldBox = await Hive.openBox("DanmuShield");
    shieldPresetBox = await Hive.openBox("DanmuShieldPreset");
  }

  T getValue<T>(dynamic key, T defaultValue) {
    try {
      final value = settingsBox.get(key, defaultValue: defaultValue) as T;
      Log.d(
        "Get LocalStorage: $key\n${_isSensitiveKey(key) ? '<redacted>' : value}",
      );
      return value;
    } catch (e) {
      Log.logPrint(e);
      return defaultValue;
    }
  }

  Future setValue<T>(dynamic key, T value) async {
    Log.d(
      "Set LocalStorage: $key\n${_isSensitiveKey(key) ? '<redacted>' : value}",
    );
    return await settingsBox.put(key, value);
  }

  Future removeValue<T>(dynamic key) async {
    Log.d("Remove LocalStorage: $key");
    return await settingsBox.delete(key);
  }

  bool _isSensitiveKey(dynamic key) => const {
        kWebDAVUri,
        kWebDAVUser,
        kWebDAVPassword,
        kBilibiliCookie,
        kDouyinCookie,
        kDouyuCookie,
        kXiaohongshuCookie,
        kKuaishouCookie,
        kKuaishouKww,
        kKuaishouSecondaryCookie,
        kKuaishouSecondaryKww,
        kKuaishouAccountPoolState,
      }.contains(key);
}
