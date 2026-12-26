import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/app_style.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/app/desktop_startup_args.dart';
import 'package:simple_live_tv_app/app/event_bus.dart';
import 'package:simple_live_tv_app/app/log.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/app/utils.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/models/db/history.dart';
import 'package:simple_live_tv_app/modules/live_room/live_room_auto_switch_policy.dart';
import 'package:simple_live_tv_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_tv_app/modules/live_room/live_room_channel.dart';
import 'package:simple_live_tv_app/modules/live_room/player/tv_danmaku_burst_scheduler.dart';
import 'package:simple_live_tv_app/modules/live_room/player/tv_danmaku_content.dart';
import 'package:simple_live_tv_app/modules/live_room/player/tv_playback_intent.dart';
import 'package:simple_live_tv_app/services/current_room_service.dart';
import 'package:simple_live_tv_app/services/auto_switch_list_service.dart';
import 'package:simple_live_tv_app/services/db_service.dart';
import 'package:simple_live_tv_app/services/douyu_account_service.dart';
import 'package:simple_live_tv_app/services/xiaohongshu_account_service.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';
import 'package:simple_live_tv_app/services/live_play_quality_presentation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

class LiveRoomController extends PlayerController with WidgetsBindingObserver {
  final Site pSite;
  final String pRoomId;
  late LiveDanmaku liveDanmaku;
  LiveRoomController({
    required this.pSite,
    required this.pRoomId,
    String? pXiaohongshuHostId,
    String? pDouyinSecUserId,
    List<LiveRoomChannel> channelContext = const <LiveRoomChannel>[],
  }) {
    _xiaohongshuHostId = pXiaohongshuHostId;
    _douyinSecUserId = pDouyinSecUserId;
    _channelContext = List<LiveRoomChannel>.unmodifiable(channelContext);
    _entryRoomId = pRoomId;
    rxSite = pSite.obs;
    rxRoomId = pRoomId.obs;
    liveDanmaku = site.liveSite.getDanmaku();
  }
  final FocusNode focusNode = FocusNode();
  String? _xiaohongshuHostId;
  String? _douyinSecUserId;
  late List<LiveRoomChannel> _channelContext;
  late String _entryRoomId;
  String? get xiaohongshuHostId => _xiaohongshuHostId;
  String? get douyinSecUserId => _douyinSecUserId;
  final danmakuStatus = ''.obs;
  int _danmakuGeneration = 0;
  final List<Worker> _accountWorkers = [];
  Future<void> _danmakuStopFuture = Future<void>.value();
  late Rx<Site> rxSite;
  Site get site => rxSite.value;
  late Rx<String> rxRoomId;
  String get roomId => rxRoomId.value;

  Rx<LiveRoomDetail?> detail = Rx<LiveRoomDetail?>(null);
  var online = 0.obs;
  var followed = false.obs;
  var specialFollowed = false.obs;
  var liveStatus = false.obs;
  Rx<LiveStatusState> roomLiveState = LiveStatusState.unknown.obs;
  var playbackLoadError = "".obs;
  var muted = false.obs;
  final userPaused = false.obs;
  final playerVolume = 100.0.obs;
  final playbackIntent = TvPlaybackIntent();
  double _lastAudibleVolume = 100;
  Future<void>? _closePlaybackFuture;
  Timer? _clockTimer;
  StreamSubscription<bool>? _bufferingSubscription;
  final _autoQualityBufferTracker = LiveRoomAutoQualityBufferTracker();
  DateTime? _lastAutoQualityDownAt;
  bool _autoSwitchingRoom = false;
  Completer<void>? _playerReopenCompleter;
  Future<void>? _nativeOpenFuture;
  final Set<Future<void>> _nativeResumeFutures = {};
  final Set<Future<void>> _nativePauseFutures = {};
  bool _mediaRecoveryInFlight = false;
  bool _playbackSessionReady = false;
  int _roomGeneration = 0;
  int _loadGeneration = 0;
  int _urlRequestGeneration = 0;
  int _playRequestGeneration = 0;
  int _recoveryOperationGeneration = 0;
  bool _recoveryExhausted = false;
  bool _disposed = false;
  String _lastShortcutKey = "";
  String _lastShortcutSource = "";
  DateTime? _lastShortcutHandledAt;

  /// 清晰度数据
  RxList<LivePlayQuality> qualites = RxList<LivePlayQuality>();

  /// 当前清晰度
  var currentQuality = -1;
  var currentQualityInfo = "".obs;
  final _qualityMismatchTracker = LivePlayQualityMismatchTracker();

  String get qualityMenuTitle {
    if (currentQuality < 0 || currentQuality >= qualites.length) {
      return "清晰度";
    }
    final requestedQuality = qualites[currentQuality].quality;
    final actualQuality = currentQualityInfo.value;
    if (actualQuality.isEmpty || actualQuality == requestedQuality) {
      return "清晰度";
    }
    return "清晰度（请求：$requestedQuality / 实际：$actualQuality）";
  }

  /// 线路数据
  RxList<String> playUrls = RxList<String>();

  Map<String, String>? playHeaders;

  /// 当前线路
  var currentLineIndex = -1;
  var currentLineInfo = "".obs;

  /// 是否处于后台
  var isBackground = false;

  /// 自动退出倒计时，单位秒
  var countdown = 60.obs;

  Timer? autoExitTimer;
  DateTime? _autoExitDeadline;
  bool _autoExitCompleting = false;

  /// 设置的自动关闭时长，单位分钟
  var autoExitMinutes = 60.obs;

  /// 是否已请求延迟自动关闭
  var delayAutoExit = false.obs;

  /// 是否启用自动关闭
  var autoExitEnable = false.obs;

  var datetime = "00:00".obs;

  void initTimer() {
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      var now = DateTime.now();
      datetime.value =
          "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
    });
  }

  /// 双击退出Flag
  bool doubleClickExit = false;

  /// 双击退出Timer
  Timer? doubleClickTimer;
  final Queue<String> _recentDanmuFingerprints = Queue<String>();
  final Map<String, int> _recentDanmuCounts = <String, int>{};
  int _recentDanmuEventsSincePrune = 0;
  RxList<LiveRepeatedDanmuSummary> liveEventFlows =
      <LiveRepeatedDanmuSummary>[].obs;
  LiveRepeatedDanmuAggregator _liveEventFlowAggregator =
      LiveRepeatedDanmuAggregator();
  Timer? _liveEventFlowTimer;
  TvDanmakuBurstScheduler? _danmakuBurstScheduler;

  TvDanmakuBurstScheduler get _danmakuScheduler =>
      _danmakuBurstScheduler ??= TvDanmakuBurstScheduler(
        onBatch: addDanmaku,
        realtime: !AppSettingsController.instance.tvPerformanceSmooth,
      );

  @override
  void onInit() {
    WidgetsBinding.instance.addObserver(this);
    _bufferingSubscription = player.stream.buffering.listen((buffering) {
      unawaited(observeNetworkBuffering(buffering));
    });
    CurrentRoomService.instance.setRoom(site, roomId);
    initTimer();
    _startLiveEventFlowTimer();
    initAutoExit();
    startWatchingAccountChanges();
    showDanmakuState.value = DesktopStartupArgs.isSecondaryDesktopInstance
        ? false
        : AppSettingsController.instance.danmuEnable.value;
    followed.value = DBService.instance.getFollowExist("${site.id}_$roomId");
    specialFollowed.value = DBService.instance.followBox
            .get("${site.id}_$roomId")
            ?.isSpecialFollow ??
        false;

    unawaited(loadData());
    unawaited(syncDesktopFullscreenState());

    super.onInit();
  }

  @visibleForTesting
  void startWatchingAccountChanges() {
    if (_disposed || _accountWorkers.isNotEmpty) return;
    if (Get.isRegistered<DouyuAccountService>()) {
      final account = Get.find<DouyuAccountService>();
      var userRevision = account.userCookieRevision;
      _accountWorkers.add(ever(account.cookieRevision, (_) {
        final nextRevision = account.userCookieRevision;
        if (nextRevision == userRevision) return;
        userRevision = nextRevision;
        if (site.id == Constant.kDouyu) _reloadForAccountChange();
      }));
    }
    if (Get.isRegistered<XiaohongshuAccountService>()) {
      final account = Get.find<XiaohongshuAccountService>();
      _accountWorkers.add(ever(account.cookieRevision, (_) {
        if (site.id != Constant.kXiaohongshu) return;
        if (_playbackSessionReady && liveStatus.value && account.usesDesktopChat) {
          unawaited(reconnectDanmaku());
          return;
        }
        _reloadForAccountChange();
      }));
    }
  }

  void _reloadForAccountChange() {
    if (_disposed) return;
    _roomGeneration++;
    _loadGeneration++;
    _urlRequestGeneration++;
    _playRequestGeneration++;
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();
    _playbackSessionReady = false;
    final generation = _roomGeneration;
    // Account services may publish the revision before assigning site.cookie.
    scheduleMicrotask(() {
      if (!_disposed && generation == _roomGeneration) {
        unawaited(refreshRoom());
      }
    });
  }

  Future<void> _stopDanmaku() {
    _danmakuGeneration++;
    final current = liveDanmaku;
    _danmakuStopFuture = _danmakuStopFuture.then((_) async {
      try {
        await current.stop();
      } catch (error, stackTrace) {
        Log.e('停止弹幕失败: $error', stackTrace);
      }
    });
    return _danmakuStopFuture;
  }

  void initAutoExit() {
    autoExitEnable.value = AppSettingsController.instance.autoExitEnable.value;
    autoExitMinutes.value =
        AppSettingsController.instance.roomAutoExitDuration.value;
    countdown.value = autoExitMinutes.value * 60;
    if (autoExitEnable.value) {
      setAutoExit();
    }
  }

  void setAutoExit() {
    if (!autoExitEnable.value) {
      autoExitTimer?.cancel();
      _autoExitDeadline = null;
      return;
    }
    autoExitTimer?.cancel();
    _autoExitCompleting = false;
    _autoExitDeadline =
        DateTime.now().add(Duration(minutes: autoExitMinutes.value));
    _refreshAutoExitCountdown();
    autoExitTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshAutoExitCountdown(),
    );
  }

  void _refreshAutoExitCountdown() {
    final deadline = _autoExitDeadline;
    if (!autoExitEnable.value || deadline == null) {
      return;
    }
    final remaining = deadline.difference(DateTime.now());
    countdown.value = remaining.isNegative ? 0 : remaining.inSeconds + 1;
    if (remaining <= Duration.zero) {
      unawaited(_completeAutoExit());
    }
  }

  Future<void> _completeAutoExit() async {
    if (_autoExitCompleting) {
      return;
    }
    _autoExitCompleting = true;
    autoExitTimer?.cancel();
    _autoExitDeadline = null;
    countdown.value = 0;
    try {
      Log.i(
          "定时关闭到点：platform=${Platform.operatingSystem} room=${site.id}/$roomId");
      await liveDanmaku.stop();
      await player.stop();
      await WakelockPlus.disable();
      if (Platform.isAndroid) {
        await SystemNavigator.pop();
      } else {
        if (Platform.isWindows) {
          await windowManager.setPreventClose(false);
        }
        await windowManager.close();
      }
    } catch (e, stackTrace) {
      Log.e("执行定时关闭失败: $e", stackTrace);
    }
  }

  void stopAutoExit() {
    autoExitEnable.value = false;
    autoExitTimer?.cancel();
    _autoExitDeadline = null;
    countdown.value = autoExitMinutes.value * 60;
  }

  Future<void> refreshRoom() async {
    _clearDanmuDedupeState();
    await loadData();
  }

  Future<void> syncDesktopFullscreenState() async {
    if (!Platform.isWindows) {
      fullScreenState.value = false;
      return;
    }
    try {
      fullScreenState.value = await windowManager.isFullScreen();
    } catch (e) {
      Log.logPrint(e);
    }
  }

  Future<void> toggleDesktopFullscreen() async {
    if (!Platform.isWindows) {
      return;
    }
    try {
      final nextValue = !await windowManager.isFullScreen();
      await windowManager.setFullScreen(nextValue);
      fullScreenState.value = nextValue;
      SmartDialog.showToast(nextValue ? "已进入全屏" : "已退出全屏");
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("切换全屏失败");
    }
  }

  void toggleDanmaku() {
    setDanmakuVisible(!showDanmakuState.value);
    SmartDialog.showToast(showDanmakuState.value ? "弹幕已开启" : "弹幕已关闭");
  }

  void setDanmakuVisible(bool enabled) {
    final changed = showDanmakuState.value != enabled;
    showDanmakuState.value = enabled;
    AppSettingsController.instance.setDanmuEnable(enabled);
    if (!enabled) _danmakuScheduler.clear();
    if (!changed || site.id != Constant.kXiaohongshu) return;
    if (enabled) {
      unawaited(reconnectDanmaku());
    } else {
      danmakuStatus.value = '';
      danmakuController?.clear();
      unawaited(_stopDanmaku());
    }
  }

  bool get canReconnectDanmaku =>
      !_disposed &&
      site.id == Constant.kXiaohongshu &&
      showDanmakuState.value &&
      liveStatus.value &&
      detail.value != null;

  Future<void> reconnectDanmaku() async {
    if (!canReconnectDanmaku) return;
    final active = detail.value!;
    final stopping = _stopDanmaku();
    final generation = _danmakuGeneration;
    danmakuStatus.value = '弹幕连接中';
    await stopping;
    if (!canReconnectDanmaku ||
        generation != _danmakuGeneration ||
        !identical(active, detail.value)) {
      return;
    }
    try {
      liveDanmaku = site.liveSite.getDanmaku();
      initDanmau();
      await liveDanmaku.start(active.danmakuData);
    } catch (_) {
      if (generation == _danmakuGeneration && canReconnectDanmaku) {
        danmakuStatus.value = '小红书弹幕暂不可用，可在设置中重连';
      }
    }
  }

  Future<void> toggleMute() async {
    if (muted.value) {
      await changeVolume(_lastAudibleVolume);
    } else {
      _lastAudibleVolume = playerVolume.value > 0 ? playerVolume.value : 100;
      await changeVolume(0);
    }
    SmartDialog.showToast(muted.value ? "已静音" : "已恢复声音");
  }

  Future<void> changeVolume(double value) async {
    final volume = value.clamp(0, 100).toDouble();
    playerVolume.value = volume;
    muted.value = volume == 0;
    if (volume > 0) _lastAudibleVolume = volume;
    if (!_disposed) await setPlayerVolume(volume);
  }

  @protected
  Future<void> pausePlayerMedia() => player.pause();

  @protected
  Future<void> resumePlayerMedia() => player.play();

  Future<void> togglePause() => setUserPaused(!userPaused.value);

  Future<void> setUserPaused(bool paused) async {
    if (_disposed || userPaused.value == paused) return;
    userPaused.value = paused;
    playbackIntent.userPaused = paused;
    if (paused) {
      _playRequestGeneration++;
      _urlRequestGeneration++;
      _resetAutomaticRecovery();
      resetPlaybackRecoveryTracking();
      await _pausePlayback();
    } else if (playbackIntent.shouldPlay) {
      if (_playbackSessionReady && _nativeOpenFuture == null) {
        await _resumeAllowedPlayback();
      } else if (playUrls.isNotEmpty) {
        await setPlayer(refreshUrls: _shouldRefreshUrlsOnPlaybackRetry);
      } else {
        await loadData();
      }
    }
  }

  Future<void> _resumeAllowedPlayback() async {
    if (_disposed || !playbackIntent.shouldPlay) return;
    _autoQualityBufferTracker.beginWarmup(playbackNow());
    final resuming = resumePlayerMedia();
    _nativeResumeFutures.add(resuming);
    try {
      await resuming;
      // A pause can arrive while the native play command is completing.
      if (!_disposed && !playbackIntent.shouldPlay) await _pausePlayback();
    } finally {
      _nativeResumeFutures.remove(resuming);
    }
  }

  Future<void> _pausePlayback() async {
    if (_disposed) return;
    final pausing = pausePlayerMedia();
    _nativePauseFutures.add(pausing);
    try {
      await pausing;
    } finally {
      _nativePauseFutures.remove(pausing);
    }
  }

  @protected
  DateTime playbackNow() => DateTime.now();

  Future<void> observeNetworkBuffering(bool buffering) async {
    if (playbackRecoveryBlocked ||
        _mediaRecoveryInFlight ||
        !AppSettingsController.instance.autoQualityDegrade.value) {
      return;
    }
    final now = playbackNow();
    if (!_autoQualityBufferTracker.update(buffering: buffering, now: now)) {
      return;
    }
    if (_lastAutoQualityDownAt != null &&
        now.difference(_lastAutoQualityDownAt!) < const Duration(seconds: 30)) {
      return;
    }
    if (currentQuality < 0 || currentQuality >= qualites.length - 1) return;
    _lastAutoQualityDownAt = now;
    Log.i('网络波动，自动降低一档清晰度：${site.id}/$roomId');
    await selectQuality(currentQuality + 1);
  }

  @override
  void hideControls() {
    super.hideControls();
    if (!_disposed && focusNode.context != null) focusNode.requestFocus();
  }

  bool handleDesktopShortcut(
    String key, {
    required String source,
  }) {
    final now = DateTime.now();
    if (_lastShortcutKey == key &&
        _lastShortcutSource != source &&
        _lastShortcutHandledAt != null &&
        now.difference(_lastShortcutHandledAt!) <
            const Duration(milliseconds: 160)) {
      _lastShortcutHandledAt = now;
      _lastShortcutSource = source;
      return true;
    }
    _lastShortcutKey = key;
    _lastShortcutSource = source;
    _lastShortcutHandledAt = now;
    switch (key) {
      case "keyF":
        unawaited(toggleDesktopFullscreen());
        return true;
      case "keyD":
        toggleDanmaku();
        return true;
      case "keyR":
        unawaited(refreshRoom());
        return true;
      case "keyM":
        unawaited(toggleMute());
        return true;
      default:
        return false;
    }
  }

  bool handleKeyboardShortcut(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.keyF) {
      return handleDesktopShortcut("keyF", source: "keyboard");
    }
    if (key == LogicalKeyboardKey.keyD) {
      return handleDesktopShortcut("keyD", source: "keyboard");
    }
    if (key == LogicalKeyboardKey.keyR) {
      return handleDesktopShortcut("keyR", source: "keyboard");
    }
    if (key == LogicalKeyboardKey.keyM) {
      return handleDesktopShortcut("keyM", source: "keyboard");
    }
    return false;
  }

  void showAutoExitSheet() {
    Utils.showRightDialog(
      child: ListView(
        padding: AppStyle.edgeInsetsA12,
        children: [
          Padding(
            padding: AppStyle.edgeInsetsA12,
            child: Text(
              "定时关闭",
              style: AppStyle.titleStyleWhite,
            ),
          ),
          Obx(
            () => SwitchListTile(
              title: Text(
                "启用定时关闭",
                style: Get.textTheme.titleMedium,
              ),
              value: autoExitEnable.value,
              onChanged: (e) {
                autoExitEnable.value = e;
                AppSettingsController.instance.setAutoExitEnable(e);
                if (e) {
                  setAutoExit();
                } else {
                  stopAutoExit();
                }
              },
            ),
          ),
          Obx(
            () => ListTile(
              enabled: autoExitEnable.value,
              title: Text(
                "自动关闭时间：${autoExitMinutes.value ~/ 60}小时${autoExitMinutes.value % 60}分钟",
                style: Get.textTheme.titleMedium,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                var value = await showTimePicker(
                  context: Get.context!,
                  initialTime: TimeOfDay(
                    hour: autoExitMinutes.value ~/ 60,
                    minute: autoExitMinutes.value % 60,
                  ),
                  initialEntryMode: TimePickerEntryMode.inputOnly,
                  builder: (_, child) {
                    return MediaQuery(
                      data: Get.mediaQuery.copyWith(
                        alwaysUse24HourFormat: true,
                      ),
                      child: child!,
                    );
                  },
                );
                if (value == null || (value.hour == 0 && value.minute == 0)) {
                  return;
                }
                var duration =
                    Duration(hours: value.hour, minutes: value.minute);
                autoExitMinutes.value = duration.inMinutes;
                AppSettingsController.instance
                    .setRoomAutoExitDuration(autoExitMinutes.value);
                if (autoExitEnable.value) {
                  setAutoExit();
                } else {
                  countdown.value = autoExitMinutes.value * 60;
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 初始化弹幕接收事件
  void initDanmau() {
    final current = liveDanmaku;
    final generation = _danmakuGeneration;
    final roomGeneration = _roomGeneration;
    final loadGeneration = _loadGeneration;
    bool isCurrent() =>
        generation == _danmakuGeneration &&
        identical(current, liveDanmaku) &&
        _isCurrentLoad(roomGeneration, loadGeneration);
    current.onMessage = (message) {
      if (isCurrent()) onWSMessage(message);
    };
    current.onClose = (message) {
      if (isCurrent()) onWSClose(message);
    };
    current.onReady = () {
      if (isCurrent()) onWSReady();
    };
  }

  /// 接收到WebSocket信息
  void onWSMessage(LiveMessage msg) {
    if (msg.type == LiveMessageType.chat) {
      if (isTvDanmakuBlocked(
          msg.message, AppSettingsController.instance.shieldList)) {
        return;
      }

      if (_isDuplicateDanmu(msg)) {
        return;
      }

      _recordLiveEventFlow(msg);

      if (!liveStatus.value || isBackground) {
        return;
      }

      _danmakuScheduler.realtime =
          !AppSettingsController.instance.tvPerformanceSmooth;
      _danmakuScheduler.add(
        buildTvDanmakuContent(
          msg,
          renderEmoji: AppSettingsController.instance.danmuRenderEmoji.value,
        ),
        generation: _loadGeneration,
      );
    } else if (msg.type == LiveMessageType.online) {
      final value = msg.data;
      if (value is int &&
          (site.id != Constant.kKuaishou || value > 0 || online.value <= 0)) {
        online.value = value;
      }
    } else if (msg.type == LiveMessageType.superChat) {
      //superChats.add(msg.data);
    }
  }

  bool _isDuplicateDanmu(LiveMessage msg) {
    final settings = AppSettingsController.instance;
    if (!settings.danmuDedupeEnable.value) {
      return false;
    }
    final strictMode = settings.danmuDedupeStrictMode;
    final fingerprint = _buildDanmuFingerprint(
      msg,
      includeUserName: !strictMode,
    );
    if (fingerprint == null) {
      return false;
    }
    final windowSize = settings.effectiveDanmuDedupeWindow;
    final duplicate = _recentDanmuCounts.containsKey(fingerprint);
    _recentDanmuFingerprints.addLast(fingerprint);
    _recentDanmuCounts[fingerprint] =
        (_recentDanmuCounts[fingerprint] ?? 0) + 1;
    if (strictMode) {
      _recentDanmuEventsSincePrune = 0;
      _pruneRecentDanmuFingerprints(windowSize);
      return duplicate;
    }

    final step = settings.danmuDedupeStep.value.clamp(1, 20).toInt();
    _recentDanmuEventsSincePrune += 1;
    final shouldPrune = _recentDanmuEventsSincePrune >= step ||
        _recentDanmuFingerprints.length > windowSize + step - 1;
    if (shouldPrune) {
      _recentDanmuEventsSincePrune = 0;
    }
    if (shouldPrune) {
      _pruneRecentDanmuFingerprints(windowSize);
    }
    return duplicate;
  }

  void _pruneRecentDanmuFingerprints(int windowSize) {
    while (_recentDanmuFingerprints.length > windowSize) {
      final removed = _recentDanmuFingerprints.removeFirst();
      final count = (_recentDanmuCounts[removed] ?? 0) - 1;
      if (count <= 0) {
        _recentDanmuCounts.remove(removed);
      } else {
        _recentDanmuCounts[removed] = count;
      }
    }
  }

  String? _buildDanmuFingerprint(
    LiveMessage msg, {
    required bool includeUserName,
  }) {
    final parts = <String>[];
    final message = _normalizeDanmuFingerprintPart(msg.message);
    if (message.isNotEmpty) {
      parts.add("m:$message");
    }
    for (final span in msg.spans ?? const <LiveMessageSpan>[]) {
      final text = _normalizeDanmuFingerprintPart(span.text ?? "");
      final imageUrl = _normalizeDanmuFingerprintPart(span.imageUrl ?? "");
      if (text.isNotEmpty) {
        parts.add("t:$text");
      }
      if (imageUrl.isNotEmpty) {
        parts.add("i:$imageUrl");
      }
    }
    for (final imageUrl in msg.imageUrls ?? const <String>[]) {
      final value = _normalizeDanmuFingerprintPart(imageUrl);
      if (value.isNotEmpty) {
        parts.add("u:$value");
      }
    }
    if (parts.isEmpty) {
      return null;
    }
    if (!includeUserName) {
      return parts.join("\u0002");
    }
    final userName = _normalizeDanmuFingerprintPart(msg.userName);
    if (userName.isEmpty) {
      return null;
    }
    return "$userName\u0001${parts.join("\u0002")}";
  }

  String _normalizeDanmuFingerprintPart(String value) {
    return value.trim().replaceAll(RegExp(r"\s+"), " ");
  }

  void _clearDanmuDedupeState() {
    _recentDanmuFingerprints.clear();
    _recentDanmuCounts.clear();
    _recentDanmuEventsSincePrune = 0;
  }

  void _startLiveEventFlowTimer() {
    _liveEventFlowTimer?.cancel();
    _liveEventFlowTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _flushLiveEventFlow(),
    );
  }

  void _recordLiveEventFlow(LiveMessage msg) {
    if (msg.userName == "LiveSysMessage") {
      return;
    }
    final settings = AppSettingsController.instance;
    if (!settings.liveEventFlowEnable.value) {
      clearLiveEventFlow();
      return;
    }
    final text = _normalizeDanmuFingerprintPart(msg.message);
    if (text.isEmpty) {
      return;
    }
    _ensureLiveEventFlowAggregatorSettings();
    _liveEventFlowAggregator.add(text);
  }

  void _flushLiveEventFlow() {
    final settings = AppSettingsController.instance;
    if (!settings.liveEventFlowEnable.value) {
      clearLiveEventFlow();
      return;
    }
    _ensureLiveEventFlowAggregatorSettings();
    final summaries = _liveEventFlowAggregator.preview(
      displayTtl: Duration(
        seconds: settings.effectiveLiveEventFlowDisplaySeconds,
      ),
    );
    liveEventFlows.assignAll(summaries);
  }

  void _ensureLiveEventFlowAggregatorSettings() {
    final settings = AppSettingsController.instance;
    final countWindow = Duration(
      seconds: settings.effectiveLiveEventFlowWindowSeconds,
    );
    final minDisplayCount = settings.effectiveLiveEventFlowMinCount;
    if (_liveEventFlowAggregator.countWindow == countWindow &&
        _liveEventFlowAggregator.minDisplayCount == minDisplayCount) {
      return;
    }
    _liveEventFlowAggregator = LiveRepeatedDanmuAggregator(
      countWindow: countWindow,
      minDisplayCount: minDisplayCount,
    );
    liveEventFlows.clear();
  }

  void clearLiveEventFlow() {
    _liveEventFlowAggregator.clear();
    liveEventFlows.clear();
  }

  /// 接收 WebSocket 关闭消息
  void onWSClose(String msg) {
    if (site.id == Constant.kXiaohongshu) {
      danmakuStatus.value = msg.isEmpty ? '弹幕连接中断，可在设置中重连' : msg;
      return;
    }
    Log.d("弹幕服务器连接状态：$msg");
    final shouldNotify = msg.contains("失败") || msg.contains("超过最大次数");
    if (shouldNotify) {
      danmakuStatus.value = '弹幕暂不可用，仍可正常观看直播';
    }
    if (shouldNotify && AppSettingsController.instance.danmuEnable.value) {
      SmartDialog.showToast("弹幕连接异常：$msg");
    }
  }

  /// WebSocket 已连接完成
  void onWSReady() {
    danmakuStatus.value = '';
    Log.d("弹幕服务器连接成功");
  }

  /// 读取房间详情。快手请求通过 [KuaishouRequestTrace] 标记为用户进房来源，
  /// 供 core 侧按来源汇总请求量；其他平台不带来源标记。
  /// resetRoom 换台后同样经 loadData 走 userEnter 来源（与手机/桌面端语义一致）。
  Future<LiveRoomDetail> _fetchRoomDetailWithSource({
    required Site requestSite,
    required String requestRoomId,
  }) {
    final provider = requestSite.liveSite;
    if (provider is XiaohongshuSite) {
      _xiaohongshuHostId ??= _channelContext
          .where((entry) =>
              entry.siteId == requestSite.id && entry.roomId == requestRoomId)
          .firstOrNull
          ?.xiaohongshuHostId;
      _xiaohongshuHostId ??= DBService.instance.followBox
          .get('${requestSite.id}_$requestRoomId')
          ?.xiaohongshuHostId;
      return provider.getRoomDetail(
          roomId: requestRoomId, hostId: _xiaohongshuHostId);
    }
    if (provider is DouyinSite) {
      return provider.getRoomDetail(
          roomId: requestRoomId, secUserId: _douyinSecUserId);
    }
    if (requestSite.id != Constant.kKuaishou) {
      return requestSite.liveSite.getRoomDetail(roomId: requestRoomId);
    }
    return KuaishouRequestTrace.run(
      KuaishouRequestSource.userEnter,
      () => requestSite.liveSite.getRoomDetail(roomId: requestRoomId),
    );
  }

  /// 加载直播间信息
  Future<void> loadData() async {
    if (_disposed) return;
    _autoQualityBufferTracker.beginWarmup(playbackNow());
    _lastAutoQualityDownAt = null;
    final requestSite = site;
    final requestRoomId = roomId;
    final roomGeneration = _roomGeneration;
    final loadGeneration = ++_loadGeneration;
    _danmakuScheduler.beginGeneration(loadGeneration);
    _urlRequestGeneration++;
    _playRequestGeneration++;
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();

    playbackLoadError.value = "";
    roomLiveState.value = LiveStatusState.unknown;
    liveStatus.value = false;
    detail.value = null;
    online.value = 0;
    qualites.clear();
    currentQuality = -1;
    currentQualityInfo.value = "";
    playUrls.clear();
    playHeaders = null;
    currentLineIndex = -1;
    currentLineInfo.value = "";
    _playbackSessionReady = false;
    try {
      pageLoadding.value = true;
      await _stopDanmaku();
      if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;
      if (requestSite.id != Constant.kXiaohongshu) {
        liveDanmaku = requestSite.liveSite.getDanmaku();
      }
      danmakuStatus.value = '';
      final loadedDetail = await _fetchRoomDetailWithSource(
        requestSite: requestSite,
        requestRoomId: requestRoomId,
      );
      if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;

      detail.value = loadedDetail;
      final provider = requestSite.liveSite;
      final snapshot = loadedDetail.data;
      if (provider is XiaohongshuSite && snapshot is XiaohongshuRoomSnapshot) {
        final host = FollowUser.normalizedHostId(snapshot.hostId);
        final box = DBService.instance.followBox;
        final existing = box.get('${requestSite.id}_$requestRoomId') ??
            (host == null
                ? null
                : box.values
                    .where((item) =>
                        item.siteId == requestSite.id &&
                        item.xiaohongshuHostId == host)
                    .firstOrNull);
        if (existing != null && Get.isRegistered<FollowUserService>()) {
          final status = await FollowUserService.instance
              .refreshXiaohongshuFollow(existing, provider,
                  verifiedDetail: loadedDetail);
          if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;
          if (status == LiveStatusState.unknown) {
            detail.value = null;
            playbackLoadError.value = '暂无法确认主播身份或直播状态，请重试';
            return;
          }
          followed.value = true;
          specialFollowed.value = existing.isSpecialFollow;
        }
        if (snapshot.liveStatusState != LiveStatusState.unknown &&
            host != null) {
          _xiaohongshuHostId = host;
        }
      }
      if (requestSite.id == Constant.kKuaishou &&
          requestRoomId == loadedDetail.roomId &&
          Get.isRegistered<FollowUserService>()) {
        unawaited(FollowUserService.instance.syncKuaishouFollow(loadedDetail));
      }
      _applyCanonicalRoomIdentity(
        requestSite: requestSite,
        requestedRoomId: requestRoomId,
        loadedDetail: loadedDetail,
      );
      final status = loadedDetail.resolvedLiveStatus;
      roomLiveState.value = status;
      liveStatus.value = status == LiveStatusState.live;

      addHistory();
      if (site.id != Constant.kKuaishou ||
          loadedDetail.online > 0 ||
          online.value <= 0) {
        online.value = loadedDetail.online;
      }
      if (TvAutoSwitchPolicy.isConfirmedOffline(status)) {
        await _tryAutoSwitchToNextLiveRoom(
          reason: TvAutoSwitchReason.liveEnd,
          roomGeneration: roomGeneration,
          loadGeneration: loadGeneration,
        );
        if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;
      }

      if (status == LiveStatusState.live) {
        await _loadPlayQualities(
          requestSite: requestSite,
          requestRoomId: requestRoomId,
          requestDetail: loadedDetail,
          roomGeneration: roomGeneration,
          loadGeneration: loadGeneration,
        );
      } else if (status == LiveStatusState.unknown) {
        playbackLoadError.value = "暂时无法确认直播状态，请重试";
      }
      if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;
      if (loadedDetail.isRecord) {
        SmartDialog.showToast("当前主播未开播，正在轮播录像");
      }

      if (requestSite.id == Constant.kXiaohongshu) {
        // WebView startup and comment retries must not delay video playback.
        unawaited(reconnectDanmaku());
      } else {
        initDanmau();
        try {
          await liveDanmaku.start(loadedDetail.danmakuData);
        } catch (error, stackTrace) {
          if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;
          danmakuStatus.value = '弹幕暂不可用，仍可正常观看直播';
          Log.e('启动弹幕失败: $error', stackTrace);
        }
      }
    } catch (e) {
      if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;
      roomLiveState.value = LiveStatusState.unknown;
      playbackLoadError.value = "加载直播间失败，请重试：$e";
    } finally {
      if (_isCurrentLoad(roomGeneration, loadGeneration)) {
        pageLoadding.value = false;
      }
    }
  }

  void _applyCanonicalRoomIdentity({
    required Site requestSite,
    required String requestedRoomId,
    required LiveRoomDetail loadedDetail,
  }) {
    if (requestSite.id != Constant.kDouyu &&
        !(requestSite.id == Constant.kXiaohongshu &&
            loadedDetail.resolvedLiveStatus == LiveStatusState.live &&
            _xiaohongshuHostId != null)) {
      return;
    }
    final canonicalRoomId = loadedDetail.roomId.trim();
    if (canonicalRoomId.isEmpty || canonicalRoomId == requestedRoomId) {
      return;
    }
    _entryRoomId = requestedRoomId;
    rxRoomId.value = canonicalRoomId;
    CurrentRoomService.instance.setRoom(requestSite, canonicalRoomId);
    followed.value = DBService.instance.getFollowExist(
      '${requestSite.id}_$canonicalRoomId',
    );
    specialFollowed.value = DBService.instance.followBox
            .get('${requestSite.id}_$canonicalRoomId')
            ?.isSpecialFollow ??
        false;
  }

  /// 初始化播放器
  Future<void> getPlayQualites() async {
    final requestSite = site;
    final requestRoomId = roomId;
    final requestDetail = detail.value;
    if (requestDetail == null) return;
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();
    await _loadPlayQualities(
      requestSite: requestSite,
      requestRoomId: requestRoomId,
      requestDetail: requestDetail,
      roomGeneration: _roomGeneration,
      loadGeneration: _loadGeneration,
    );
  }

  Future<void> _loadPlayQualities({
    required Site requestSite,
    required String requestRoomId,
    required LiveRoomDetail requestDetail,
    required int roomGeneration,
    required int loadGeneration,
  }) async {
    if (!_isCurrentLoad(roomGeneration, loadGeneration)) return;
    final requestGeneration = ++_urlRequestGeneration;
    _playRequestGeneration++;
    _playbackSessionReady = false;
    playbackLoadError.value = "";
    qualites.clear();
    currentQuality = -1;
    currentQualityInfo.value = "";
    _qualityMismatchTracker.reset();
    playUrls.clear();
    playHeaders = null;
    currentLineIndex = -1;
    currentLineInfo.value = "";
    try {
      final playQualites =
          await requestSite.liveSite.getPlayQualites(detail: requestDetail);
      if (!_isCurrentUrlRequest(
          roomGeneration, loadGeneration, requestGeneration)) {
        return;
      }

      if (playQualites.isEmpty) {
        playbackLoadError.value = "无法读取播放清晰度，请稍后重试";
        Log.e(
          "播放清晰度列表为空：${requestSite.id}/$requestRoomId",
          StackTrace.current,
        );
        return;
      }
      qualites.value = playQualites;
      var qualityLevel = AppSettingsController.instance.qualityLevel.value;
      if (qualityLevel == 2) {
        //最高
        currentQuality = 0;
      } else if (qualityLevel == 0) {
        //最低
        currentQuality = playQualites.length - 1;
      } else {
        //中间值
        int middle = (playQualites.length / 2).floor();
        currentQuality = middle;
      }

      await _loadPlayUrl(
        requestSite: requestSite,
        requestRoomId: requestRoomId,
        requestDetail: requestDetail,
        qualityIndex: currentQuality,
        roomGeneration: roomGeneration,
        loadGeneration: loadGeneration,
      );
    } catch (e, stackTrace) {
      if (!_isCurrentUrlRequest(
          roomGeneration, loadGeneration, requestGeneration)) {
        return;
      }
      Log.e("读取播放清晰度失败：${requestSite.id}/$requestRoomId error=$e", stackTrace);
      playbackLoadError.value = e.toString();
    }
  }

  Future<void> getPlayUrl() async {
    final requestSite = site;
    final requestRoomId = roomId;
    final requestDetail = detail.value;
    final qualityIndex = currentQuality;
    if (requestDetail == null ||
        qualityIndex < 0 ||
        qualityIndex >= qualites.length) {
      return;
    }
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();
    playbackLoadError.value = "";
    final roomGeneration = _roomGeneration;
    final loadGeneration = _loadGeneration;
    await _loadPlayUrl(
      requestSite: requestSite,
      requestRoomId: requestRoomId,
      requestDetail: requestDetail,
      qualityIndex: qualityIndex,
      roomGeneration: roomGeneration,
      loadGeneration: loadGeneration,
    );
  }

  Future<void> selectQuality(int qualityIndex) async {
    if (_disposed || qualityIndex < 0 || qualityIndex >= qualites.length) {
      return;
    }
    if (currentQuality != qualityIndex) {
      currentQuality = qualityIndex;
      _qualityMismatchTracker.reset();
    }
    final requestDetail = detail.value;
    if (requestDetail == null) return;
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();
    playbackLoadError.value = "";
    await _loadPlayUrl(
      requestSite: site,
      requestRoomId: roomId,
      requestDetail: requestDetail,
      qualityIndex: qualityIndex,
      roomGeneration: _roomGeneration,
      loadGeneration: _loadGeneration,
    );
  }

  Future<void> _loadPlayUrl({
    required Site requestSite,
    required String requestRoomId,
    required LiveRoomDetail requestDetail,
    required int qualityIndex,
    required int roomGeneration,
    required int loadGeneration,
  }) async {
    if (!_isCurrentLoad(roomGeneration, loadGeneration) ||
        qualityIndex < 0 ||
        qualityIndex >= qualites.length) {
      return;
    }
    final requestGeneration = ++_urlRequestGeneration;
    _playRequestGeneration++;
    _playbackSessionReady = false;
    final quality = qualites[qualityIndex];
    playUrls.clear();
    playHeaders = null;
    currentLineInfo.value = "";
    currentLineIndex = -1;
    try {
      final playUrl = await requestSite.liveSite
          .getPlayUrls(detail: requestDetail, quality: quality);
      if (!_isCurrentUrlRequest(
        roomGeneration,
        loadGeneration,
        requestGeneration,
      )) {
        return;
      }
      if (playUrl.urls.isEmpty) {
        playbackLoadError.value = "无法读取播放地址，请稍后重试";
        return;
      }
      _applyActualQuality(
        requestedQuality: quality,
        actualQuality: playUrl.actualQuality,
      );
      playUrls.value = playUrl.urls;
      playHeaders = playUrl.headers;
      currentLineIndex = 0;
      currentLineInfo.value = "线路${currentLineIndex + 1}";
      mediaErrorRetryCount = 0;
      _recoveryExhausted = false;
      await setPlayer();
    } catch (e, stackTrace) {
      if (!_isCurrentUrlRequest(
        roomGeneration,
        loadGeneration,
        requestGeneration,
      )) {
        return;
      }
      Log.e("读取播放地址失败：${requestSite.id}/$requestRoomId error=$e", stackTrace);
      playbackLoadError.value = e.toString();
    }
  }

  Future<bool> _reloadPlayUrls({bool silent = false}) async {
    final requestSite = site;
    final requestDetail = detail.value;
    final qualityIndex = currentQuality;
    if (requestDetail == null ||
        qualityIndex < 0 ||
        qualityIndex >= qualites.length) {
      return false;
    }
    final roomGeneration = _roomGeneration;
    final loadGeneration = _loadGeneration;
    if (!_isCurrentLoad(roomGeneration, loadGeneration)) return false;
    final requestGeneration = ++_urlRequestGeneration;
    final quality = qualites[qualityIndex];
    final playUrl = await requestSite.liveSite
        .getPlayUrls(detail: requestDetail, quality: quality);
    if (!_isCurrentUrlRequest(
      roomGeneration,
      loadGeneration,
      requestGeneration,
    )) {
      return false;
    }
    if (playUrl.urls.isEmpty) {
      if (!silent) {
        SmartDialog.showToast("无法读取播放地址");
      }
      return false;
    }
    _applyActualQuality(
      requestedQuality: quality,
      actualQuality: playUrl.actualQuality,
    );
    playUrls.value = playUrl.urls;
    playHeaders = playUrl.headers;
    if (currentLineIndex < 0) {
      currentLineIndex = 0;
    } else if (currentLineIndex >= playUrls.length) {
      currentLineIndex = playUrls.length - 1;
    }
    currentLineInfo.value = "线路${currentLineIndex + 1}";
    return true;
  }

  void _applyActualQuality({
    required LivePlayQuality requestedQuality,
    required LivePlayQuality? actualQuality,
  }) {
    final presentation = LivePlayQualityPresentation(
      requestedQuality: requestedQuality,
      actualQuality: actualQuality,
    );
    currentQualityInfo.value = presentation.display;
    final notice = _qualityMismatchTracker.update(presentation);
    if (notice != null) SmartDialog.showToast(notice);
  }

  @protected
  Future<void> stopCurrentPlayer() => player.stop();

  @protected
  Future<void> openPlayerMedia(Media media) => player.open(media, play: false);

  @protected
  Future<void> setPlayerVolume(double volume) => player.setVolume(volume);

  Future<void> changePlayLine(int index) async {
    if (index < 0 || index >= playUrls.length) return;
    _urlRequestGeneration++;
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();
    playbackLoadError.value = "";
    await _changePlayLine(index);
  }

  Future<void> _changePlayLine(int index) async {
    currentLineIndex = index;
    mediaErrorRetryCount = 0;
    await setPlayer();
  }

  Future<void> setPlayer({bool refreshUrls = false}) async {
    if (_disposed || !playbackIntent.shouldPlay) return;
    final expectedRoomGeneration = _roomGeneration;
    final expectedLoadGeneration = _loadGeneration;
    final requestGeneration = ++_playRequestGeneration;
    final requestSite = site;
    final requestRoomId = roomId;
    _playbackSessionReady = false;
    while (_playerReopenCompleter != null) {
      await _playerReopenCompleter!.future;
      if (!_isCurrentPlaybackRequest(
        expectedRoomGeneration,
        expectedLoadGeneration,
        requestGeneration,
      )) {
        return;
      }
    }
    final completer = Completer<void>();
    _playerReopenCompleter = completer;
    try {
      if (refreshUrls) {
        var reloaded = false;
        try {
          reloaded = await _reloadPlayUrls(silent: true);
        } catch (e, stackTrace) {
          Log.e("刷新播放地址失败，将重开旧地址：${requestSite.id}/$requestRoomId error=$e",
              stackTrace);
        }
        if (!_isCurrentPlaybackRequest(
          expectedRoomGeneration,
          expectedLoadGeneration,
          requestGeneration,
        )) {
          return;
        }
        if (!reloaded) {
          Log.w("刷新播放地址失败，回退为重新打开当前线路");
        }
      }
      if (!_isCurrentPlaybackRequest(
            expectedRoomGeneration,
            expectedLoadGeneration,
            requestGeneration,
          ) ||
          currentLineIndex < 0 ||
          currentLineIndex >= playUrls.length) {
        return;
      }
      final playUrl = playUrls[currentLineIndex];
      final requestHeaders = playHeaders;
      currentLineInfo.value = "线路${currentLineIndex + 1}";
      errorMsg.value = "";
      await initializePlayer();
      if (!_isCurrentPlaybackRequest(
        expectedRoomGeneration,
        expectedLoadGeneration,
        requestGeneration,
      )) {
        return;
      }
      // 此时新媒体即将打开，起播期间发生的真实错误也需要进入恢复流程。
      _playbackSessionReady = true;
      _autoQualityBufferTracker.beginWarmup(playbackNow());
      beginPlaybackGeneration();
      final opening = openPlayerMedia(
        Media(
          playUrl,
          httpHeaders: requestHeaders,
        ),
      );
      _nativeOpenFuture = opening;
      try {
        await opening;
      } finally {
        if (identical(_nativeOpenFuture, opening)) _nativeOpenFuture = null;
      }
      Log.i('媒体打开完成：generation=$playbackGeneration');
      // Pause invalidates the request, but must still win over a late native
      // open. This request holds the reopen lock, so no newer open can race it.
      if (!_disposed && !playbackIntent.shouldPlay) await _pausePlayback();
      if (!_isCurrentPlaybackRequest(
        expectedRoomGeneration,
        expectedLoadGeneration,
        requestGeneration,
      )) {
        return;
      }
      playbackLoadError.value = "";
      await _resumeAllowedPlayback();
      if (!_isCurrentPlaybackRequest(
          expectedRoomGeneration, expectedLoadGeneration, requestGeneration)) {
        return;
      }
      await setPlayerVolume(playerVolume.value);

      Log.d("播放链接\r\n：$playUrl");
    } catch (e, stackTrace) {
      Log.e("重新打开播放器失败: $e", stackTrace);
      if (_isCurrentPlaybackRequest(
        expectedRoomGeneration,
        expectedLoadGeneration,
        requestGeneration,
      )) {
        _playbackSessionReady = true;
        playbackLoadError.value = "播放器打开失败，请重试：$e";
        // 等当前重开流程释放互斥标记，再按普通播放错误进入下一次恢复。
        Timer.run(() {
          if (_isCurrentPlaybackRequest(
            expectedRoomGeneration,
            expectedLoadGeneration,
            requestGeneration,
          )) {
            unawaited(mediaError(e.toString()));
          }
        });
      }
    } finally {
      if (identical(_playerReopenCompleter, completer)) {
        _playerReopenCompleter = null;
      }
      if (!completer.isCompleted) completer.complete();
    }
  }

  bool get _shouldRefreshUrlsOnPlaybackRetry =>
      site.id == Constant.kHuya || site.id == Constant.kDouyu;

  @override
  Future<void> mediaEnd() async {
    await _recoverPlayback(ended: true);
  }

  int mediaErrorRetryCount = 0;

  @override
  Future<void> mediaError(String error) async {
    await _recoverPlayback(ended: false, error: error);
  }

  Future<void> _recoverPlayback(
      {required bool ended, String error = ""}) async {
    if (_mediaRecoveryInFlight ||
        _recoveryExhausted ||
        !_playbackSessionReady ||
        _disposed ||
        !playbackIntent.shouldPlay) {
      return;
    }
    final recoveryGeneration = ++_recoveryOperationGeneration;
    final expectedRoomGeneration = _roomGeneration;
    final expectedLoadGeneration = _loadGeneration;
    final requestSite = site;
    final requestRoomId = roomId;
    _mediaRecoveryInFlight = true;
    try {
      if (mediaErrorRetryCount < 2) {
        Log.d("${ended ? '播放结束' : '播放失败'}，尝试第${mediaErrorRetryCount + 1}次刷新");
        if (mediaErrorRetryCount == 1) {
          await waitForPlaybackRetry();
        }
        if (!_isCurrentRecovery(
          expectedRoomGeneration,
          expectedLoadGeneration,
          recoveryGeneration,
        )) {
          return;
        }
        mediaErrorRetryCount += 1;
        await setPlayer(refreshUrls: _shouldRefreshUrlsOnPlaybackRetry);
        return;
      }

      if (!_isCurrentRecovery(
        expectedRoomGeneration,
        expectedLoadGeneration,
        recoveryGeneration,
      )) {
        return;
      }
      if (playUrls.length - 1 == currentLineIndex) {
        _recoveryExhausted = true;
        await _handleExhaustedPlayback(
          requestSite: requestSite,
          requestRoomId: requestRoomId,
          roomGeneration: expectedRoomGeneration,
          loadGeneration: expectedLoadGeneration,
          recoveryGeneration: recoveryGeneration,
        );
      } else {
        await _changePlayLine(currentLineIndex + 1);
      }
    } finally {
      if (recoveryGeneration == _recoveryOperationGeneration) {
        _mediaRecoveryInFlight = false;
      }
    }
  }

  @override
  Future<void> reopenPlaybackForRenderFallback() async {
    if (playbackRecoveryBlocked) return;
    await setPlayer(refreshUrls: _shouldRefreshUrlsOnPlaybackRetry);
  }

  @override
  bool get playbackRecoveryBlocked =>
      !_playbackSessionReady ||
      _recoveryExhausted ||
      _disposed ||
      !playbackIntent.shouldPlay;

  @override
  bool get playbackRecoveryPending =>
      _playbackSessionReady && (mediaErrorRetryCount > 0 || _recoveryExhausted);

  @override
  void playbackStable() {
    if (!_playbackSessionReady ||
        roomLiveState.value == LiveStatusState.offline) {
      return;
    }
    mediaErrorRetryCount = 0;
    _recoveryExhausted = false;
    playbackLoadError.value = "";
    errorMsg.value = "";
    roomLiveState.value = LiveStatusState.live;
    liveStatus.value = true;
    Log.d("播放已连续稳定 30 秒，重置自动恢复次数");
  }

  Future<void> _handleExhaustedPlayback({
    required Site requestSite,
    required String requestRoomId,
    required int roomGeneration,
    required int loadGeneration,
    required int recoveryGeneration,
  }) async {
    LiveStatusState state;
    try {
      state = await requestSite.liveSite.getLiveStatusState(
        roomId: requestRoomId,
      );
      if (!_isCurrentRecovery(
          roomGeneration, loadGeneration, recoveryGeneration)) {
        return;
      }
      if (state == LiveStatusState.offline) {
        await waitForOfflineConfirmation();
        if (!_isCurrentRecovery(
            roomGeneration, loadGeneration, recoveryGeneration)) {
          return;
        }
        state = await requestSite.liveSite.getLiveStatusState(
          roomId: requestRoomId,
        );
        if (!_isCurrentRecovery(
            roomGeneration, loadGeneration, recoveryGeneration)) {
          return;
        }
      }
    } catch (e, stackTrace) {
      if (!_isCurrentRecovery(
          roomGeneration, loadGeneration, recoveryGeneration)) {
        return;
      }
      Log.e("查询直播状态失败：${requestSite.id}/$requestRoomId error=$e", stackTrace);
      state = LiveStatusState.unknown;
    }

    if (TvAutoSwitchPolicy.isConfirmedOffline(state)) {
      roomLiveState.value = LiveStatusState.offline;
      liveStatus.value = false;
      playbackLoadError.value = "";
      await _tryAutoSwitchToNextLiveRoom(
        reason: TvAutoSwitchReason.liveEnd,
        roomGeneration: roomGeneration,
        loadGeneration: loadGeneration,
      );
      return;
    }

    if (state == LiveStatusState.live) {
      roomLiveState.value = LiveStatusState.live;
      liveStatus.value = true;
      playbackLoadError.value = "直播流已中断，请重试或切换线路";
    } else {
      roomLiveState.value = LiveStatusState.unknown;
      playbackLoadError.value = "播放恢复失败，暂时无法确认直播状态";
    }
    await _tryAutoSwitchToNextLiveRoom(
      reason: TvAutoSwitchReason.playbackFailure,
      roomGeneration: roomGeneration,
      loadGeneration: loadGeneration,
    );
  }

  @protected
  Future<void> waitForPlaybackRetry() =>
      Future<void>.delayed(const Duration(seconds: 1));

  @protected
  Future<void> waitForOfflineConfirmation() =>
      Future<void>.delayed(const Duration(seconds: 1));

  bool _isCurrentLoad(int roomGeneration, int loadGeneration) =>
      !_disposed &&
      roomGeneration == _roomGeneration &&
      loadGeneration == _loadGeneration;

  bool _isCurrentRecovery(
    int roomGeneration,
    int loadGeneration,
    int recoveryGeneration,
  ) =>
      _isCurrentLoad(roomGeneration, loadGeneration) &&
      recoveryGeneration == _recoveryOperationGeneration &&
      playbackIntent.shouldPlay;

  bool _isCurrentUrlRequest(
    int roomGeneration,
    int loadGeneration,
    int requestGeneration,
  ) =>
      _isCurrentLoad(roomGeneration, loadGeneration) &&
      requestGeneration == _urlRequestGeneration;

  bool _isCurrentPlaybackRequest(
    int roomGeneration,
    int loadGeneration,
    int requestGeneration,
  ) =>
      _isCurrentLoad(roomGeneration, loadGeneration) &&
      requestGeneration == _playRequestGeneration &&
      playbackIntent.shouldPlay;

  void _resetAutomaticRecovery() {
    _recoveryOperationGeneration++;
    _mediaRecoveryInFlight = false;
    _recoveryExhausted = false;
    mediaErrorRetryCount = 0;
  }

  @override
  String playbackStallSourceIdentity(String activeUri) {
    return "${site.id}|$roomId|$currentQuality|$currentLineIndex";
  }

  @override
  bool get playbackRecoveryInFlight =>
      !_playbackSessionReady || _mediaRecoveryInFlight;

  Future<void> _tryAutoSwitchToNextLiveRoom({
    required TvAutoSwitchReason reason,
    int? roomGeneration,
    int? loadGeneration,
  }) async {
    final settings = AppSettingsController.instance;
    final enabled = TvAutoSwitchPolicy.isEnabled(
      reason: reason,
      onLiveEnd: settings.autoSwitchNextOnLiveEnd.value,
      onPlaybackFailure: settings.autoSwitchNextOnPlaybackFailure.value,
    );
    if (!enabled || _autoSwitchingRoom) {
      return;
    }

    final playlistEnabled = settings.autoSwitchPlaylistOnly.value;
    if (playlistEnabled && !Get.isRegistered<AutoSwitchListService>()) {
      return;
    }
    final playlist = playlistEnabled ? AutoSwitchListService.instance : null;
    if (playlist != null) {
      if (playlist.items.isEmpty) return;
      if (roomGeneration != null &&
          loadGeneration != null &&
          !_isCurrentLoad(roomGeneration, loadGeneration)) {
        return;
      }
      await playlist.refreshStatuses();
      if (roomGeneration != null &&
          loadGeneration != null &&
          !_isCurrentLoad(roomGeneration, loadGeneration)) {
        return;
      }
      final target = playlist.nextLive(
        '${site.id}_$roomId',
        random: settings.autoSwitchPlaylistRandom.value,
      );
      if (target == null || target.id == '${site.id}_$roomId') return;
      final targetSite = Sites.allSites[target.siteId];
      if (targetSite == null) return;
      if (roomGeneration != null &&
          loadGeneration != null &&
          !_isCurrentLoad(roomGeneration, loadGeneration)) {
        return;
      }
      _autoSwitchingRoom = true;
      try {
        SmartDialog.showToast(
          reason == TvAutoSwitchReason.liveEnd
              ? "当前直播已结束，已切换到轮播列表中的下一个直播间"
              : "当前直播播放失败，已切换到轮播列表中的下一个直播间",
        );
        await resetRoom(targetSite, target.roomId);
      } finally {
        _autoSwitchingRoom = false;
      }
      return;
    }

    final liveChannels = FollowUserService.instance.livingList.toList();
    if (liveChannels.isEmpty) {
      return;
    }

    final currentId = "${site.id}_$roomId";
    final currentIndex =
        liveChannels.indexWhere((item) => item.id == currentId);
    final candidates =
        liveChannels.where((item) => item.id != currentId).toList();
    if (candidates.isEmpty) {
      return;
    }

    FollowUser target;
    if (currentIndex < 0 || currentIndex >= liveChannels.length - 1) {
      target = candidates.first;
    } else {
      target = liveChannels[currentIndex + 1];
      if (target.id == currentId) {
        target = candidates.first;
      }
    }

    _autoSwitchingRoom = true;
    try {
      SmartDialog.showToast(
        reason == TvAutoSwitchReason.liveEnd
            ? "当前直播已结束，已切换到下一个直播间"
            : "当前直播播放失败，已切换到下一个直播间",
      );
      await resetRoom(Sites.allSites[target.siteId]!, target.roomId);
    } finally {
      _autoSwitchingRoom = false;
    }
  }

  /// 添加历史记录
  void addHistory() {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    var history = DBService.instance.getHistory(id);
    if (history != null) {
      history.updateTime = DateTime.now();
    }
    history ??= History(
      id: id,
      roomId: roomId,
      siteId: site.id,
      userName: detail.value?.userName ?? "",
      face: detail.value?.userAvatar ?? "",
      updateTime: DateTime.now(),
    );

    DBService.instance.addOrUpdateHistory(history);
  }

  /// 关注用户
  void followUser() {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    if (site.id == Constant.kXiaohongshu &&
        (followed.value ||
            detail.value!.resolvedLiveStatus == LiveStatusState.unknown)) {
      return;
    }
    DBService.instance.addFollow(
      FollowUser(
        id: id,
        roomId: roomId,
        siteId: site.id,
        xiaohongshuHostId: _xiaohongshuHostId,
        userName: detail.value?.userName ?? "",
        roomTitle: site.id == Constant.kKuaishou
            ? KuaishouSite.followTitle(detail.value!)
            : '',
        roomCover: site.id == Constant.kKuaishou ? detail.value!.cover : '',
        face: detail.value?.userAvatar ?? "",
        addTime: DateTime.now(),
      ),
    );
    followed.value = true;
    specialFollowed.value = false;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
    SmartDialog.showToast("已关注");
  }

  /// 取消关注用户
  void removeFollowUser() async {
    if (detail.value == null) {
      return;
    }
    // if (!await Utils.showAlertDialog("确定要取消关注该用户吗？", title: "取消关注")) {
    //   return;
    // }

    var id = "${site.id}_$roomId";
    DBService.instance.deleteFollow(id);
    followed.value = false;
    specialFollowed.value = false;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
    SmartDialog.showToast("已取消关注");
  }

  void toggleSpecialFollow(bool enabled) {
    if (detail.value == null) {
      return;
    }
    final id = "${site.id}_$roomId";
    if (site.id == Constant.kXiaohongshu &&
        detail.value!.resolvedLiveStatus == LiveStatusState.unknown) {
      return;
    }
    var follow = DBService.instance.followBox.get(id);
    follow ??= FollowUser(
      id: id,
      roomId: roomId,
      siteId: site.id,
      xiaohongshuHostId: _xiaohongshuHostId,
      userName: detail.value?.userName ?? "",
      face: detail.value?.userAvatar ?? "",
      addTime: DateTime.now(),
    );
    follow.setSpecialFollow(enabled, DBService.instance.followBox.values);
    DBService.instance.addFollow(follow);
    followed.value = true;
    specialFollowed.value = enabled;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
    SmartDialog.showToast(enabled ? "已设为特别关注" : "已取消特别关注");
  }

  Future<void> resetRoom(Site site, String roomId) async {
    if (this.site == site && this.roomId == roomId) {
      return;
    }

    _roomGeneration += 1;
    final roomGeneration = _roomGeneration;
    _xiaohongshuHostId = null;
    _douyinSecUserId = null;
    _loadGeneration += 1;
    _urlRequestGeneration++;
    _playRequestGeneration++;
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();
    _playbackSessionReady = false;
    rxSite.value = site;
    rxRoomId.value = roomId;
    _entryRoomId = roomId;
    detail.value = null;
    roomLiveState.value = LiveStatusState.unknown;
    liveStatus.value = false;
    playbackLoadError.value = "";
    online.value = 0;
    pageLoadding.value = false;
    qualites.clear();
    currentQuality = -1;
    currentQualityInfo.value = "";
    _qualityMismatchTracker.reset();
    CurrentRoomService.instance.setRoom(site, roomId);
    followed.value = DBService.instance.getFollowExist("${site.id}_$roomId");
    specialFollowed.value = DBService.instance.followBox
            .get("${site.id}_$roomId")
            ?.isSpecialFollow ??
        false;

    // 清除全部消息
    await _stopDanmaku();
    if (_disposed || roomGeneration != _roomGeneration) return;
    _clearDanmuDedupeState();
    clearLiveEventFlow();

    danmakuController?.clear();

    // 停止播放
    await stopCurrentPlayer();

    // 刷新信息
    if (_disposed || roomGeneration != _roomGeneration) return;
    await loadData();
  }

  List<LiveRoomChannel> get _switchableChannels {
    if (_channelContext.isNotEmpty) return _channelContext;
    return List<LiveRoomChannel>.unmodifiable(
      FollowUserService.instance.livingList.map(
        (item) => LiveRoomChannel(
          siteId: item.siteId,
          roomId: item.roomId,
        ),
      ),
    );
  }

  Iterable<String> get _currentRoomIds sync* {
    yield roomId;
    yield _entryRoomId;
    final detailRoomId = detail.value?.roomId;
    if (detailRoomId != null) yield detailRoomId;
  }

  Future<void> _switchChannel(LiveRoomChannelDirection direction) async {
    final roomGeneration = _roomGeneration;
    final currentSiteId = site.id;
    final currentRoomIds = _currentRoomIds.toList(growable: false);
    final settings = Get.isRegistered<AppSettingsController>()
        ? AppSettingsController.instance
        : null;
    final usePlaylist = settings?.autoSwitchPlaylistOnly.value == true &&
        Get.isRegistered<AutoSwitchListService>();
    List<LiveRoomChannel> channels;
    if (usePlaylist) {
      final playlist = AutoSwitchListService.instance;
      if (playlist.items.isEmpty) {
        SmartDialog.showToast("轮播列表为空");
        return;
      }
      await playlist.refreshStatuses();
      if (_disposed || roomGeneration != _roomGeneration) return;
      channels = List<LiveRoomChannel>.unmodifiable(
        playlist.items.where((item) => item.liveStatus == 2).map(
              (item) => LiveRoomChannel(
                siteId: item.siteId,
                roomId: item.roomId,
              ),
            ),
      );
    } else {
      channels = _switchableChannels;
    }
    if (channels.isEmpty) {
      SmartDialog.showToast("没有正在直播的频道");
      return;
    }
    var target = LiveRoomChannelResolver.neighbor(
      channels,
      siteId: currentSiteId,
      roomIds: currentRoomIds,
      direction: direction,
    );
    if (target == null && usePlaylist) {
      target = direction == LiveRoomChannelDirection.next
          ? channels.first
          : channels.last;
    }
    if (target == null) {
      SmartDialog.showToast("当前直播间不在直播列表中");
      return;
    }
    final targetSite = Sites.allSites[target.siteId];
    if (targetSite == null) return;
    if (!usePlaylist) setChannelContext(channels);
    unawaited(resetRoom(targetSite, target.roomId));
  }

  void nextChannel() =>
      unawaited(_switchChannel(LiveRoomChannelDirection.next));

  void prevChannel() =>
      unawaited(_switchChannel(LiveRoomChannelDirection.previous));

  void setChannelContext(Iterable<LiveRoomChannel> channels) {
    _channelContext = List<LiveRoomChannel>.unmodifiable(channels);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (_disposed) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      Log.d("进入后台");
      //进入后台，关闭弹幕
      danmakuController?.clear();
      isBackground = true;
      playbackIntent.suspend(TvPlaybackSuspension.background);
      _playRequestGeneration++;
      _urlRequestGeneration++;
      _resetAutomaticRecovery();
      resetPlaybackRecoveryTracking();
      unawaited(_pausePlayback());
    } else
    //返回前台
    if (state == AppLifecycleState.resumed) {
      if (!isBackground) return;
      Log.d("返回前台");
      _refreshAutoExitCountdown();
      isBackground = false;
      playbackIntent.resume(TvPlaybackSuspension.background);
      if (playbackIntent.shouldPlay && !_disposed) {
        if (_playbackSessionReady && _nativeOpenFuture == null) {
          unawaited(_resumeAllowedPlayback());
        } else if (playUrls.isNotEmpty) {
          unawaited(setPlayer(refreshUrls: _shouldRefreshUrlsOnPlaybackRetry));
        } else {
          unawaited(loadData());
        }
      }
    }
  }

  @override
  void onClose() {
    unawaited(closePlaybackSession());
    super.onClose();
  }

  /// Await this before replacing the single-room route with a multi-room route.
  Future<void> closePlaybackSession() => _closePlaybackFuture ??= _closeRoom();

  @override
  Future<void> closePlayerSession() async {
    // Dispose after an issued native open completes; disposing first permits
    // its completion to touch an already released native player.
    try {
      await Future.wait([
        if (_nativeOpenFuture != null) _nativeOpenFuture!,
        ..._nativeResumeFutures,
        ..._nativePauseFutures,
      ]);
    } catch (_) {
      // The opening request owns error reporting.
    }
    await super.closePlayerSession();
  }

  Future<void> _closeRoom() async {
    _disposed = true;
    for (final worker in _accountWorkers) {
      worker.dispose();
    }
    _accountWorkers.clear();
    playbackIntent.close();
    disposeStream();
    final reopening = _playerReopenCompleter;
    _playerReopenCompleter = null;
    if (reopening != null && !reopening.isCompleted) reopening.complete();
    WidgetsBinding.instance.removeObserver(this);
    _roomGeneration += 1;
    _loadGeneration += 1;
    _urlRequestGeneration++;
    _playRequestGeneration++;
    _resetAutomaticRecovery();
    invalidatePlaybackGeneration();
    _playbackSessionReady = false;
    autoExitTimer?.cancel();
    _clockTimer?.cancel();
    await _bufferingSubscription?.cancel();
    doubleClickTimer?.cancel();
    hideControlsTimer?.cancel();
    hideSeekTipTimer?.cancel();
    await _stopDanmaku();
    _liveEventFlowTimer?.cancel();
    clearLiveEventFlow();
    _danmakuBurstScheduler?.dispose();

    danmakuController = null;
    focusNode.dispose();
    await closePlayerSession();
  }
}
