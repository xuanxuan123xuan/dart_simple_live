import 'dart:async';
import 'dart:io';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/app/log.dart';
import 'package:simple_live_tv_app/modules/multi_room/multi_room_models.dart';
import 'package:simple_live_tv_app/services/mpv_options_service.dart';
import 'package:simple_live_tv_app/utils/tv_danmaku_content.dart';
import 'package:simple_live_tv_app/widgets/tv_danmaku_burst_scheduler.dart';

class MultiRoomPlayerController extends GetxController {
  final MultiRoomItem item;

  /// 仅用于测试注入帧调度；生产环境走真实帧回调。
  final TvDanmakuFrameScheduler? danmakuFrameScheduler;

  MultiRoomPlayerController(
    this.item, {
    this.danmakuFrameScheduler,
  });

  late final Player player = Player(
    configuration: PlayerConfiguration(
      title: item.userName,
      logLevel: MPVLogLevel.error,
    ),
  );
  late final VideoController videoController = VideoController(
    player,
    configuration: MpvOptionsService.videoControllerConfiguration(),
  );

  final detail = Rx<LiveRoomDetail?>(null);
  final loading = true.obs;
  final liveStatus = false.obs;
  final errorText = "".obs;
  final muted = true.obs;
  final qualityInfo = "".obs;
  final lineInfo = "".obs;

  /// 是否显示本格弹幕，跟随弹幕总开关。
  final showDanmaku = true.obs;

  /// 缓存的弹幕画布，避免重建时丢失弹幕状态。
  Widget? danmakuView;

  List<LivePlayQuality> _qualities = const [];
  List<String> _playUrls = const [];
  Map<String, String>? _playHeaders;
  int _qualityIndex = -1;
  int _lineIndex = 0;
  int _mediaErrorRetryCount = 0;
  bool _disposed = false;
  StreamSubscription<String>? _errorSubscription;
  StreamSubscription<bool>? _completedSubscription;
  StreamSubscription? _logSubscription;

  /// 本格弹幕连接
  late LiveDanmaku liveDanmaku = item.site.liveSite.getDanmaku();

  /// 本格弹幕画布控制器，由 `TvDanmakuView` 创建后回传。
  DanmakuController? danmakuController;

  /// 弹幕播放代次，切换/停止时递增，旧连接的消息不会再进入新画布。
  int _danmakuGeneration = 0;
  bool _danmakuActive = false;
  bool _danmakuManuallyStopped = false;
  int _danmakuReconnectCount = 0;
  Timer? _danmakuReconnectTimer;
  static const int _maxDanmakuReconnect = 5;

  late final TvDanmakuBurstScheduler _danmakuScheduler =
      TvDanmakuBurstScheduler(
    onFlush: _flushDanmaku,
    scheduleFrame: danmakuFrameScheduler,
  );

  String get title {
    final roomTitle = detail.value?.title.trim();
    if (roomTitle != null && roomTitle.isNotEmpty) {
      return roomTitle;
    }
    return item.userName;
  }

  @override
  void onInit() {
    super.onInit();
    showDanmaku.value = AppSettingsController.instance.danmuEnable.value;
    _initPlayerStreams();
    unawaited(MpvOptionsService.applyToPlayer(player));
    unawaited(load());
  }

  void _initPlayerStreams() {
    _errorSubscription = player.stream.error.listen((event) {
      Log.d("多屏同播播放器错误：${item.site.id}/${item.roomId} $event");
      if (event.contains('no sound.')) {
        return;
      }

      // Fix TV多开灰屏: 检测流错误并自动重试
      if (_isStreamError(event)) {
        unawaited(_handleStreamError(event));
        return;
      }

      unawaited(_handleMediaError(event));
    });
    _completedSubscription = player.stream.completed.listen((event) {
      if (event) {
        unawaited(_handleMediaEnd());
      }
    });
    _logSubscription = player.stream.log.listen((event) {
      Log.d("多屏同播播放器日志：${item.site.id}/${item.roomId} ${event.text}");
    });
  }

  // Fix TV多开灰屏: 判断是否为流错误
  bool _isStreamError(String error) {
    return error.contains('mbedtls_ssl_read') ||
        error.contains('Packet corrupt') ||
        error.contains('Packet corupt') ||
        error.contains('tls:') ||
        error.contains('Invalid NAL unit') ||
        error.contains('missing picture');
  }

  // Fix TV多开灰屏: 处理流错误，自动重试解码器
  Future<void> _handleStreamError(String error) async {
    if (_disposed || _playUrls.isEmpty) {
      return;
    }

    Log.w(
      "多屏同播检测到流错误，尝试恢复：${item.site.id}/${item.roomId} $error",
    );

    // 短暂暂停再恢复，触发重新连接
    try {
      await player.pause();
      await Future.delayed(const Duration(milliseconds: 500));
      if (!_disposed) {
        await player.play();
      }
    } catch (e, stackTrace) {
      Log.e(
        "多屏同播恢复流失败：${item.site.id}/${item.roomId} $e",
        stackTrace,
      );
      // 恢复失败，走线路切换逻辑
      await _handleMediaError(error);
    }
  }

  /// 读取多屏同播格子房间详情。
  ///
  /// 快手请求通过 [KuaishouRequestTrace] 标记为多开来源，保留高优先级但
  /// 仍遵守协调器最小间隔，与手机/桌面端多开行为保持一致；其他平台不标记来源。
  Future<LiveRoomDetail> _fetchRoomDetail() {
    if (item.site.id != Constant.kKuaishou) {
      return item.site.liveSite.getRoomDetail(roomId: item.roomId);
    }
    return KuaishouRequestTrace.run(
      KuaishouRequestSource.multiRoom,
      () => item.site.liveSite.getRoomDetail(roomId: item.roomId),
    );
  }

  Future<void> load() async {
    loading.value = true;
    errorText.value = "";
    liveStatus.value = false;
    // 重新加载前先丢弃上一轮待渲染的弹幕，避免旧连接的消息落到新画布。
    await stopDanmaku();
    try {
      await player.stop();
      Log.i("多屏同播开始加载房间：${item.site.id}/${item.roomId}");
      final roomDetail = await _fetchRoomDetail();
      if (_disposed) {
        return;
      }
      Log.i(
        "多屏同播房间详情：${item.site.id}/${item.roomId} "
        "status=${roomDetail.status} record=${roomDetail.isRecord} "
        "title=${roomDetail.title}",
      );
      detail.value = roomDetail;
      liveStatus.value = roomDetail.status || roomDetail.isRecord;
      if (!liveStatus.value) {
        errorText.value = "未开播";
        return;
      }
      await _loadQualities(roomDetail);
      await _loadPlayUrls(roomDetail);
      loading.value = false;
      await _openCurrentUrl();
      unawaited(_startDanmaku(roomDetail));
    } catch (e) {
      Log.e(
        "多屏同播加载失败：${item.site.id}/${item.roomId} $e",
        StackTrace.current,
      );
      errorText.value = e.toString();
    } finally {
      if (!_disposed) {
        loading.value = false;
      }
    }
  }

  Future<void> _loadQualities(LiveRoomDetail roomDetail) async {
    _qualities = await item.site.liveSite.getPlayQualites(detail: roomDetail);
    if (_qualities.isEmpty) {
      throw Exception("无法读取播放清晰度");
    }
    final qualityLevel = Platform.isAndroid
        ? 0
        : AppSettingsController.instance.qualityLevel.value;
    if (qualityLevel == 2) {
      _qualityIndex = 0;
    } else if (qualityLevel == 0) {
      _qualityIndex = _qualities.length - 1;
    } else {
      _qualityIndex = (_qualities.length / 2).floor();
    }
    qualityInfo.value = _qualities[_qualityIndex].quality;
    Log.i(
      "多屏同播清晰度：${item.site.id}/${item.roomId} "
      "selected=${qualityInfo.value} index=$_qualityIndex total=${_qualities.length}",
    );
  }

  Future<void> _loadPlayUrls(LiveRoomDetail roomDetail) async {
    final playUrl = await item.site.liveSite.getPlayUrls(
      detail: roomDetail,
      quality: _qualities[_qualityIndex],
    );
    if (playUrl.urls.isEmpty) {
      throw Exception("无法读取播放地址");
    }
    _playUrls = playUrl.urls;
    _playHeaders = playUrl.headers;
    _lineIndex = 0;
    _mediaErrorRetryCount = 0;
    lineInfo.value = "线路${_lineIndex + 1}";
    Log.i(
      "多屏同播播放地址：${item.site.id}/${item.roomId} "
      "quality=${qualityInfo.value} urls=${_playUrls.length} "
      "headers=${_playHeaders?.keys.join(',') ?? ''}",
    );
  }

  Future<void> _openCurrentUrl() async {
    if (_playUrls.isEmpty || _lineIndex < 0 || _lineIndex >= _playUrls.length) {
      throw Exception("播放线路为空");
    }
    errorText.value = "";
    Log.i(
      "多屏同播打开播放器：${item.site.id}/${item.roomId} "
      "line=${_lineIndex + 1}/${_playUrls.length} muted=${muted.value}",
    );
    unawaited(
      player
          .open(Media(_playUrls[_lineIndex], httpHeaders: _playHeaders))
          .catchError((Object e, StackTrace stackTrace) {
        Log.e(
          "多屏同播打开播放链接失败：${item.site.id}/${item.roomId} $e",
          stackTrace,
        );
        if (!_disposed) {
          unawaited(_handleMediaError(e.toString()));
        }
      }),
    );
    await player.setVolume(muted.value ? 0 : 100);
    Log.d(
      "多屏同播播放链接：${item.site.id}/${item.roomId} "
      "线路${_lineIndex + 1}/${_playUrls.length} ${_playUrls[_lineIndex]}",
    );
  }

  Future<void> _handleMediaEnd() async {
    if (_disposed || _playUrls.isEmpty) {
      return;
    }
    if (_lineIndex < _playUrls.length - 1) {
      Log.w(
        "多屏同播播放结束，切换线路：${item.site.id}/${item.roomId} "
        "from=${_lineIndex + 1}",
      );
      _lineIndex += 1;
      _mediaErrorRetryCount = 0;
      lineInfo.value = "线路${_lineIndex + 1}";
      await _openCurrentUrl();
      return;
    }
    errorText.value = "播放已结束";
    Log.w("多屏同播播放结束：${item.site.id}/${item.roomId}");
  }

  Future<void> _handleMediaError(String error) async {
    if (_disposed || _playUrls.isEmpty) {
      return;
    }
    if (_mediaErrorRetryCount < 2) {
      _mediaErrorRetryCount += 1;
      Log.w(
        "多屏同播播放错误，重试当前线路：${item.site.id}/${item.roomId} "
        "line=${_lineIndex + 1} retry=$_mediaErrorRetryCount error=$error",
      );
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!_disposed) {
        await _openCurrentUrl();
      }
      return;
    }
    if (_lineIndex < _playUrls.length - 1) {
      Log.w(
        "多屏同播播放错误，切换线路：${item.site.id}/${item.roomId} "
        "from=${_lineIndex + 1} error=$error",
      );
      _lineIndex += 1;
      _mediaErrorRetryCount = 0;
      lineInfo.value = "线路${_lineIndex + 1}";
      await _openCurrentUrl();
      return;
    }
    errorText.value = "播放失败：$error";
    Log.e(
      "多屏同播播放失败：${item.site.id}/${item.roomId} $error",
      StackTrace.current,
    );
  }

  /// 由 `TvDanmakuView` 创建画布后回传渲染控制器。
  void initDanmakuController(DanmakuController controller) {
    danmakuController = controller;
    if (!showDanmaku.value) {
      controller.clear();
    }
  }

  /// 处理一条聊天消息。
  ///
  /// 与单直播间共用 [buildTvDanmakuContentItem]，图片表情和混排顺序不会在
  /// 多开链路上丢失；[renderEmoji]/[smooth] 未显式传入时读取当前设置。
  void handleDanmakuMessage(
    LiveMessage msg, {
    bool? renderEmoji,
    bool? smooth,
    int? generation,
  }) {
    if (_disposed || msg.type != LiveMessageType.chat) {
      return;
    }
    if (generation != null && generation != _danmakuGeneration) {
      // 旧连接（上一代次）的消息不再进入当前画布。
      return;
    }
    if (!liveStatus.value || !showDanmaku.value) {
      return;
    }

    final settings = (renderEmoji == null || smooth == null)
        ? AppSettingsController.instance
        : null;
    final emojiEnabled = renderEmoji ?? settings!.danmuRenderEmoji.value;
    final smoothEnabled = smooth ?? settings!.tvPerformanceSmooth.value;

    _danmakuScheduler.setSmooth(smoothEnabled);
    _danmakuScheduler.enqueue(
      buildTvDanmakuContentItem(msg, renderEmoji: emojiEnabled),
    );
  }

  void _flushDanmaku(List<DanmakuContentItem> items) {
    if (_disposed) {
      return;
    }
    final controller = danmakuController;
    if (controller == null) {
      return;
    }
    for (final item in items) {
      controller.addDanmaku(item);
    }
  }

  Future<void> _startDanmaku(LiveRoomDetail roomDetail) async {
    if (_disposed || _danmakuActive || !showDanmaku.value) {
      return;
    }
    // 重连时丢掉断线前积压的弹幕，避免旧内容成批涌入。
    _danmakuScheduler.clear();
    final generation = _danmakuGeneration;
    _danmakuActive = true;
    _danmakuManuallyStopped = false;
    liveDanmaku.onMessage = (LiveMessage msg) {
      handleDanmakuMessage(msg, generation: generation);
    };
    liveDanmaku.onClose = (String msg) {
      _danmakuActive = false;
      Log.d("多屏同播弹幕关闭：${item.site.id}/${item.roomId} $msg");
      _scheduleDanmakuReconnect(generation);
    };
    liveDanmaku.onReady = () {
      Log.d("多屏同播弹幕已连接：${item.site.id}/${item.roomId}");
      _danmakuReconnectCount = 0;
      _danmakuReconnectTimer?.cancel();
    };
    try {
      await liveDanmaku.start(roomDetail.danmakuData);
    } catch (e) {
      _danmakuActive = false;
      if (!_disposed && !_danmakuManuallyStopped) {
        // 弹幕连不上不影响看画面，只记日志。
        Log.e(
          "多屏同播弹幕启动失败：${item.site.id}/${item.roomId} $e",
          StackTrace.current,
        );
      }
    }
  }

  /// 弹幕意外断开后指数退避重连（3s/6s/12s…）。
  void _scheduleDanmakuReconnect(int generation) {
    if (_disposed ||
        _danmakuManuallyStopped ||
        !liveStatus.value ||
        generation != _danmakuGeneration) {
      return;
    }
    if (_danmakuReconnectCount >= _maxDanmakuReconnect) {
      return;
    }
    _danmakuReconnectCount += 1;
    final delay = Duration(seconds: 3 * (1 << (_danmakuReconnectCount - 1)));
    _danmakuReconnectTimer?.cancel();
    _danmakuReconnectTimer = Timer(delay, () {
      if (_disposed ||
          _danmakuManuallyStopped ||
          !liveStatus.value ||
          generation != _danmakuGeneration) {
        return;
      }
      final roomDetail = detail.value;
      if (roomDetail != null) {
        unawaited(_startDanmaku(roomDetail));
      }
    });
  }

  /// 停止本格弹幕：丢弃待渲染队列、断开连接并清空画布。
  Future<void> stopDanmaku() async {
    _danmakuManuallyStopped = true;
    _danmakuActive = false;
    _danmakuReconnectTimer?.cancel();
    _danmakuReconnectTimer = null;
    _danmakuReconnectCount = 0;
    // 代次切换：旧队列和旧连接的消息都不再被渲染。
    _danmakuGeneration += 1;
    _danmakuScheduler.clear();
    liveDanmaku.onMessage = null;
    liveDanmaku.onClose = null;
    liveDanmaku.onReady = null;
    try {
      await liveDanmaku.stop();
    } catch (e) {
      Log.d("多屏同播弹幕停止异常：${item.site.id}/${item.roomId} $e");
    }
    danmakuController?.clear();
    // stop() 后的实例不可复用，重新取一个干净的。
    liveDanmaku = item.site.liveSite.getDanmaku();
  }

  Future<void> refreshRoom() async {
    await load();
  }

  Future<void> toggleMute() async {
    muted.value = !muted.value;
    await player.setVolume(muted.value ? 0 : 100);
  }

  @override
  void onClose() {
    _disposed = true;
    _danmakuGeneration += 1;
    _danmakuScheduler.dispose();
    _danmakuReconnectTimer?.cancel();
    liveDanmaku.onMessage = null;
    liveDanmaku.onClose = null;
    liveDanmaku.onReady = null;
    unawaited(liveDanmaku.stop());
    danmakuController = null;
    unawaited(_errorSubscription?.cancel());
    unawaited(_completedSubscription?.cancel());
    unawaited(_logSubscription?.cancel());
    unawaited(player.stop());
    unawaited(player.dispose());
    super.onClose();
  }
}
