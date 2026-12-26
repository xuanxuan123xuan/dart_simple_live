import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/bulk_data_import_service.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/huya_account_service.dart';
import 'package:simple_live_app/services/douyin_account_service.dart';
import 'package:simple_live_app/services/kuaishou_account_service.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/services/xiaohongshu_account_service.dart';
import 'package:simple_live_app/widgets/sync_progress_dialog.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/sync_mode_dialog.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:uuid/uuid.dart';

class RemoteSyncRoomController extends BaseController {
  final String roomId;
  final SignalRService signalR = SignalRService();
  RemoteSyncRoomController(this.roomId) {
    if (roomId.isNotEmpty) {
      currentRoomId.value = roomId;
    }
  }
  StreamSubscription? _roomDestroyedSubscription;
  StreamSubscription? _roomUserUpdatedSubscription;
  StreamSubscription? _onFavoriteSubscription;
  StreamSubscription? _onHistorySubscription;
  StreamSubscription? _onShieldWordSubscription;
  StreamSubscription? _onBiliAccountSubscription;
  StreamSubscription? _onDouyinAccountSubscription;
  StreamSubscription? _onKuaishouAccountSubscription;
  StreamSubscription? _onDouyuAccountSubscription;
  StreamSubscription? _onHuyaAccountSubscription;
  StreamSubscription? _onXiaohongshuAccountSubscription;
  var currentRoomId = "--".obs;
  RxList<RoomUser> roomUsers = <RoomUser>[].obs;
  bool get hasValidRoomId =>
      currentRoomId.value.trim().length == SignalRService.kRoomIdLength;

  bool get canSendAccountCredentials => hasAccountTargets(
        roomUsers,
        selfConnectionId: signalR.hubConnection.connectionId,
      );

  static bool hasAccountTargets(
    Iterable<RoomUser> users, {
    String? selfConnectionId,
  }) {
    final selfId = selfConnectionId?.trim() ?? "";
    final receivers = users.where((user) {
      if (user.isSelf || (selfId.isNotEmpty && user.connectionId == selfId)) {
        return false;
      }
      return true;
    }).toList();
    return receivers.isNotEmpty;
  }

  Timer? _timer;

  Future<Resp> _sendJsonChunks<T>({
    required List<T> items,
    required bool overlay,
    required String label,
    required String action,
    required Object? Function(T item) toJson,
  }) async {
    final batchId = const Uuid().v4();
    final policy = BulkDataImportService.policyForCount(items.length);
    final chunkSize = policy.scale == BulkDataScale.normal
        ? items.length
        : policy.dbBatchSize;
    final chunkTotal =
        items.isEmpty ? 1 : ((items.length - 1) ~/ chunkSize) + 1;
    Log.i("房间发送$label：count=${items.length} scale=${policy.label}");
    if (items.isEmpty) {
      SyncProgressDialog.update(SyncProgress(
        stage: "发送$label",
        current: 0,
        total: 0,
        message: "发送空列表",
      ));
      return signalR.sendContent(
        roomName: currentRoomId.value,
        action: action,
        overlay: overlay,
        content: json.encode(const []),
        extraPayload: {
          "batchId": batchId,
          "chunkIndex": 1,
          "chunkTotal": 1,
          "itemStart": 0,
          "itemEnd": 0,
          "itemTotal": 0,
        },
      );
    }
    Resp? lastResp;
    for (var start = 0; start < items.length; start += chunkSize) {
      final end = (start + chunkSize).clamp(0, items.length).toInt();
      final chunkIndex = (start ~/ chunkSize) + 1;
      final chunk = items.sublist(start, end);
      final content = json.encode(chunk.map(toJson).toList());
      SyncProgressDialog.update(SyncProgress(
        stage: "发送$label",
        current: end,
        total: items.length,
        message: "发送第 $chunkIndex/$chunkTotal 段，$end/${items.length}",
      ));
      lastResp = await signalR.sendContent(
        roomName: currentRoomId.value,
        action: action,
        overlay: overlay && start == 0,
        content: content,
        extraPayload: {
          "batchId": batchId,
          "chunkIndex": chunkIndex,
          "chunkTotal": chunkTotal,
          "itemStart": start,
          "itemEnd": end,
          "itemTotal": items.length,
        },
      );
      Log.i(
        "房间发送$label分段：${start + 1}-$end/${items.length} bytes=${content.length}",
      );
      if (!lastResp.isSuccess) {
        return lastResp;
      }
      await Future<void>.delayed(Duration.zero);
    }
    return lastResp ?? Resp(false, "没有可同步的数据", null);
  }

  var countDown = 600.obs;

  @override
  void onInit() {
    connect();
    super.onInit();
  }

  void connect() async {
    try {
      listenSignalR();
      // 总超时兜底：部分网络下 IOWebSocketChannel.connect 的
      // ready 可能长期不完成，避免页面无限停在"连接中"。
      await signalR.connect().timeout(const Duration(seconds: 20));
      if (signalR.state == SignalRConnectionState.connected) {
        if (roomId.isEmpty) {
          createRoom();
        } else {
          joinRoom(roomId);
        }
      }
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("连接同步服务失败：${_formatSyncError(e)}");
      Get.back();
    }
  }

  void createRoom() async {
    try {
      var resp = await signalR.createRoom();
      if (resp.isSuccess && (resp.data?.trim().isNotEmpty ?? false)) {
        currentRoomId.value = resp.data!.trim();
        _startTimer();
      } else {
        SmartDialog.showToast(
          resp.message.isEmpty
              ? "创建房间失败：服务未返回房间号"
              : "创建房间失败：${_formatSyncError(resp.message)}",
        );
        Get.back();
      }
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("创建房间失败：${_formatSyncError(e)}");
      Get.back();
    }
  }

  void _startTimer() {
    // 倒计时5分钟，自动关闭页面
    countDown.value = 600;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      countDown--;
      if (countDown <= 0) {
        timer.cancel();
        Get.back();
      }
    });
  }

  void joinRoom(String roomId) async {
    try {
      var resp = await signalR.joinRoom(roomId);
      if (!resp.isSuccess) {
        SmartDialog.showToast(resp.message);
        Get.back();
      }
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("加入房间失败：${_formatSyncError(e)}");
      Get.back();
    }
  }

  String _formatSyncError(Object e) {
    final text =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    if (text.isEmpty) {
      return "未知错误";
    }
    return text;
  }

  void listenSignalR() {
    _roomDestroyedSubscription = signalR.onRoomDestroyedStream.listen((roomId) {
      SmartDialog.showToast("房间已被销毁");
      Get.back();
    });
    _roomUserUpdatedSubscription = signalR.onRoomUserUpdatedStream.listen(
      (roomUsers) {
        this.roomUsers.assignAll(roomUsers);
      },
    );
    _onFavoriteSubscription = signalR.onFavoriteStream.listen((data) {
      onReceiveFavorite(data);
    });
    _onHistorySubscription = signalR.onHistoryStream.listen((data) {
      onReceiveHistory(data);
    });
    _onShieldWordSubscription = signalR.onShieldWordStream.listen((data) {
      onReceiveShieldWord(data);
    });
    _onBiliAccountSubscription =
        signalR.onBiliAccountStream.listen(_queueAccount(onReceiveBiliAccount));
    _onDouyinAccountSubscription = signalR.onDouyinAccountStream
        .listen(_queueAccount(onReceiveDouyinAccount));
    _onKuaishouAccountSubscription = signalR.onKuaishouAccountStream
        .listen(_queueAccount(onReceiveKuaishouAccount));
    _onDouyuAccountSubscription = signalR.onDouyuAccountStream
        .listen(_queueAccount(onReceiveDouyuAccount));
    _onHuyaAccountSubscription =
        signalR.onHuyaAccountStream.listen(_queueAccount(onReceiveHuyaAccount));
    _onXiaohongshuAccountSubscription = signalR.onXiaohongshuAccountStream
        .listen(_queueAccount(onReceiveXiaohongshuAccount));
  }

  final _inbox = RoomSyncInbox(onTimeout: (kind) {
    SmartDialog.showToast('$kind同步超时，未导入不完整的数据');
  });

  Future<void> _receive(String kind, RoomSyncPayload payload,
      Future<void> Function(RoomSyncPayload) apply) async {
    try {
      await _inbox.receive(kind, payload, apply);
    } catch (error) {
      SmartDialog.showToast('$kind同步失败，请重新发送');
      Log.logPrint(error);
    }
  }

  SyncProgress _stageProgress(String stage, RoomSyncPayload payload) {
    final total =
        payload.itemTotal > 0 ? payload.itemTotal : payload.chunkTotal;
    final current =
        payload.itemTotal > 0 ? payload.itemEnd : payload.chunkIndex;
    return SyncProgress(
      stage: stage,
      current: current,
      total: total,
      message: payload.chunkTotal > 1
          ? "接收第 ${payload.chunkIndex}/${payload.chunkTotal} 段"
          : stage,
    );
  }

  SyncProgressCallback _wrapPayloadProgress(RoomSyncPayload payload) {
    return (progress) {
      if (payload.itemTotal <= 0) {
        SyncProgressDialog.update(progress);
        return;
      }
      final current = (payload.itemStart + progress.current)
          .clamp(0, payload.itemTotal)
          .toInt();
      SyncProgressDialog.update(SyncProgress(
        stage: progress.stage,
        current: current,
        total: payload.itemTotal,
        message: "${progress.stage} $current/${payload.itemTotal}",
      ));
    };
  }

  Future<void> onReceiveFavorite(RoomSyncPayload payload) =>
      _receive('关注', payload, _importFavorite);

  Future<void> _importFavorite(RoomSyncPayload payload) async {
    try {
      SyncProgressDialog.show(_stageProgress("接收关注", payload));
      final stopwatch = Stopwatch()..start();
      var jsonBody = json.decode(payload.content);
      if (jsonBody is! List) {
        throw const FormatException("关注列表格式不是数组");
      }
      final result = await BulkDataImportService.importFollowUsers(
        jsonBody,
        overwrite: payload.overlay,
        onProgress: _wrapPayloadProgress(payload),
      );
      stopwatch.stop();
      Log.i(
        "房间同步关注完成：${result.logSummary} bytes=${payload.content.length} elapsed=${stopwatch.elapsedMilliseconds}ms",
      );
      if (payload.isLastChunk) {
        EventBus.instance.emit(Constant.kUpdateFollow, 0);
        SmartDialog.showToast(
          "已同步关注列表（${payload.itemTotal > 0 ? payload.itemTotal : result.imported} 条）",
        );
        SyncProgressDialog.dismiss();
      }
    } catch (e) {
      SyncProgressDialog.dismiss();
      SmartDialog.showToast("同步失败:$e");
      Log.logPrint(e);
    }
  }

  Future<void> onReceiveHistory(RoomSyncPayload payload) =>
      _receive('历史', payload, _importHistory);

  Future<void> _importHistory(RoomSyncPayload payload) async {
    try {
      SyncProgressDialog.show(_stageProgress("接收历史", payload));
      final stopwatch = Stopwatch()..start();
      var jsonBody = json.decode(payload.content);
      if (jsonBody is! List) {
        throw const FormatException("历史记录格式不是数组");
      }
      final result = await BulkDataImportService.importHistories(
        jsonBody,
        overwrite: payload.overlay,
        onProgress: _wrapPayloadProgress(payload),
      );
      stopwatch.stop();
      Log.i(
        "房间同步历史完成：${result.logSummary} bytes=${payload.content.length} elapsed=${stopwatch.elapsedMilliseconds}ms",
      );
      if (payload.isLastChunk) {
        SmartDialog.showToast(
          "已同步历史记录（${payload.itemTotal > 0 ? payload.itemTotal : result.imported} 条）",
        );
        EventBus.instance.emit(Constant.kUpdateHistory, 0);
        SyncProgressDialog.dismiss();
      }
    } catch (e) {
      SyncProgressDialog.dismiss();
      SmartDialog.showToast("同步失败:$e");
      Log.logPrint(e);
    }
  }

  Future<void> onReceiveShieldWord(RoomSyncPayload payload) =>
      _receive('屏蔽词', payload, _importShieldWord);

  Future<void> _importShieldWord(RoomSyncPayload payload) async {
    try {
      SyncProgressDialog.show(_stageProgress("接收屏蔽词", payload));
      final stopwatch = Stopwatch()..start();
      var jsonBody = json.decode(payload.content);
      if (jsonBody is! List) {
        throw const FormatException("屏蔽词格式不是数组");
      }
      final result = await BulkDataImportService.importShieldValues(
        jsonBody,
        overwrite: payload.overlay,
        onProgress: _wrapPayloadProgress(payload),
      );
      stopwatch.stop();
      Log.i(
        "房间同步屏蔽词完成：${result.logSummary} bytes=${payload.content.length} elapsed=${stopwatch.elapsedMilliseconds}ms",
      );
      if (payload.isLastChunk) {
        SmartDialog.showToast(
          "已同步屏蔽词（${payload.itemTotal > 0 ? payload.itemTotal : result.imported} 条）",
        );
        SyncProgressDialog.dismiss();
      }
    } catch (e) {
      SyncProgressDialog.dismiss();
      SmartDialog.showToast("同步失败:$e");
      Log.logPrint(e);
    }
  }

  // 一个房间可连续发来多个平台凭据，依次确认以免弹窗互相遮挡。
  Future<void> _accountQueue = Future.value();
  int _accountGeneration = 0;

  void Function(RoomSyncPayload) _queueAccount(
      Future<void> Function(RoomSyncPayload) receive) {
    final generation = _accountGeneration;
    return (payload) {
      _accountQueue = _accountQueue.then((_) async {
        if (isClosed || generation != _accountGeneration) return;
        await receive(payload);
      }).catchError((Object error) {
        Log.w('账号接收失败：${error.runtimeType}');
      });
    };
  }

  Future<void> onReceiveBiliAccount(RoomSyncPayload payload) async {
    if (!await Utils.showAlertDialog('是否接收并保存哔哩哔哩账号登录信息？', title: '接收账号')) {
      return;
    }
    try {
      var jsonBody = json.decode(payload.content);
      if (jsonBody is! Map) {
        throw const FormatException("账号数据格式不是对象");
      }
      var cookie = jsonBody['cookie']?.toString() ?? "";
      if (cookie.isEmpty) {
        throw const FormatException("账号 Cookie 为空");
      }
      BiliBiliAccountService.instance.setCookie(cookie);
      BiliBiliAccountService.instance.loadUserInfo();
      SmartDialog.showToast('已同步哔哩哔哩账号');
    } catch (e) {
      SmartDialog.showToast("账号同步失败，请重试");
      Log.w('接收账号失败：${e.runtimeType}');
    }
  }

  Future<void> onReceiveDouyinAccount(RoomSyncPayload payload) async {
    if (!await Utils.showAlertDialog('是否接收并保存抖音账号登录信息？', title: '接收账号')) return;
    try {
      var jsonBody = json.decode(payload.content);
      if (jsonBody is! Map) {
        throw const FormatException("账号数据格式不是对象");
      }
      var cookie = jsonBody['cookie']?.toString() ?? "";
      if (cookie.isEmpty) {
        throw const FormatException("账号 Cookie 为空");
      }
      DouyinAccountService.instance.setCookie(cookie);
      SmartDialog.showToast('已同步抖音账号');
    } catch (e) {
      SmartDialog.showToast("账号同步失败，请重试");
      Log.w('接收账号失败：${e.runtimeType}');
    }
  }

  Future<void> onReceiveKuaishouAccount(RoomSyncPayload payload) async {
    if (!await Utils.showAlertDialog('是否接收并保存快手账号登录信息？', title: '接收账号')) return;
    try {
      var jsonBody = json.decode(payload.content);
      if (jsonBody is! Map) {
        throw const FormatException("账号数据格式不是对象");
      }
      KuaishouAccountService.instance.importBackupMap(jsonBody);
      SmartDialog.showToast('已同步快手账号');
    } catch (e) {
      SmartDialog.showToast("账号同步失败，请重试");
      Log.w('接收账号失败：${e.runtimeType}');
    }
  }

  Future<void> onReceiveDouyuAccount(RoomSyncPayload payload) async {
    if (!await Utils.showAlertDialog('是否接收并保存斗鱼账号登录信息？', title: '接收账号')) return;
    try {
      final raw = json.decode(payload.content);
      final cookie = SyncAccountType.readCredentialCookie(
        raw,
        accountType: SyncAccountType.douyu,
      );
      if (cookie == null ||
          !await DouyuAccountService.instance.setCookie(cookie)) {
        throw const FormatException("斗鱼账号凭据无效");
      }
      SmartDialog.showToast('已同步斗鱼账号');
    } catch (e) {
      SmartDialog.showToast("同步斗鱼账号失败，请重试");
      Log.w("房间斗鱼账号导入失败：${e.runtimeType}");
    }
  }

  Future<void> onReceiveXiaohongshuAccount(RoomSyncPayload payload) async {
    if (!await Utils.showAlertDialog('是否接收并保存小红书账号登录信息？', title: '接收账号')) {
      return;
    }
    try {
      final raw = json.decode(payload.content);
      final cookie = SyncAccountType.readCredentialCookie(
        raw,
        accountType: SyncAccountType.xiaohongshu,
      );
      if (cookie == null ||
          !await XiaohongshuAccountService.instance.setCookie(cookie)) {
        throw const FormatException("小红书账号凭据无效");
      }
      SmartDialog.showToast('已同步小红书账号');
    } catch (e) {
      SmartDialog.showToast("同步小红书账号失败，请重试");
      Log.w("房间小红书账号导入失败：${e.runtimeType}");
    }
  }

  Future<void> onReceiveHuyaAccount(RoomSyncPayload payload) async {
    if (!await Utils.showAlertDialog('是否接收并保存虎牙账号登录信息？', title: '接收账号')) return;
    try {
      final cookie = SyncAccountType.readCredentialCookie(
          json.decode(payload.content),
          accountType: SyncAccountType.huya);
      if (cookie == null) throw const FormatException('虎牙账号凭据无效');
      HuyaAccountService.instance.setCookie(cookie);
      SmartDialog.showToast('已同步虎牙账号');
    } catch (_) {
      SmartDialog.showToast('同步虎牙账号失败');
    }
  }

  void syncFollow() async {
    try {
      if (roomUsers.length <= 1) {
        SmartDialog.showToast("无设备连接");
        return;
      }

      final overlay = await chooseSyncMode('关注和标签');
      if (overlay == null) return;
      SyncProgressDialog.show(const SyncProgress(stage: "准备发送关注"));
      var users = DBService.instance.getFollowList();
      var resp = await _sendJsonChunks(
        items: users,
        label: "关注",
        action: "SendFavorite",
        overlay: overlay,
        toJson: (item) => item.toJson(),
      );
      if (resp.isSuccess) {
        SmartDialog.showToast("已发送关注列表");
      } else {
        SmartDialog.showToast("发送失败:${resp.message}");
      }
    } catch (e) {
      SmartDialog.showToast("发送失败:$e");
      Log.logPrint(e);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  void syncHistory() async {
    try {
      if (roomUsers.length <= 1) {
        SmartDialog.showToast("无设备连接");
        return;
      }
      final overlay = await chooseSyncMode('观看记录');
      if (overlay == null) return;
      SyncProgressDialog.show(const SyncProgress(stage: "准备发送历史"));
      var histores = DBService.instance.getHistores();
      var resp = await _sendJsonChunks(
        items: histores,
        label: "历史",
        action: "SendHistory",
        overlay: overlay,
        toJson: (item) => item.toJson(),
      );
      if (resp.isSuccess) {
        SmartDialog.showToast("已发送历史记录");
      } else {
        SmartDialog.showToast("发送失败:${resp.message}");
      }
    } catch (e) {
      SmartDialog.showToast("发送失败:$e");
      Log.logPrint(e);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  void syncBlockedWord() async {
    try {
      if (roomUsers.length <= 1) {
        SmartDialog.showToast("无设备连接");
        return;
      }
      final overlay = await chooseSyncMode('屏蔽词');
      if (overlay == null) return;
      SyncProgressDialog.show(const SyncProgress(stage: "准备发送屏蔽词"));
      var shieldList = AppSettingsController.instance.allShieldValues.toList();
      var resp = await _sendJsonChunks(
        items: shieldList,
        label: "屏蔽词",
        action: "SendShieldWord",
        overlay: overlay,
        toJson: (item) => item,
      );
      if (resp.isSuccess) {
        SmartDialog.showToast("已发送屏蔽词");
      } else {
        SmartDialog.showToast("发送失败:${resp.message}");
      }
    } catch (e) {
      SmartDialog.showToast("发送失败:$e");
      Log.logPrint(e);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  Future<void> syncAllAccounts() async {
    if (!canSendAccountCredentials) {
      SmartDialog.showToast("无设备连接");
      return;
    }
    final items = <_AccountSyncItem>[
      if (BiliBiliAccountService.instance.logined.value)
        _AccountSyncItem(
          label: "哔哩哔哩",
          action: "SendBiliAccount",
          content: {"cookie": BiliBiliAccountService.instance.cookie},
        ),
      if (DouyinAccountService.instance.hasCookie.value)
        _AccountSyncItem(
          label: "抖音",
          action: "SendDouyinAccount",
          content: {
            "accountType": SyncAccountType.douyin,
            "cookie": DouyinAccountService.instance.cookie,
          },
        ),
      if (KuaishouAccountService.instance.primary.isConfigured ||
          KuaishouAccountService.instance.secondary.isConfigured)
        _AccountSyncItem(
          label: "快手",
          action: "SendKuaishouAccount",
          content: {
            ...KuaishouAccountService.instance.exportBackupMap(),
            "accountType": SyncAccountType.kuaishou,
          },
        ),
      if (DouyuAccountService.instance.hasCookie.value)
        _AccountSyncItem(
          label: "斗鱼",
          action: "SendDouyuAccount",
          content: SyncAccountType.credentialsEnvelope(
            accountType: SyncAccountType.douyu,
            cookie: DouyuAccountService.instance.cookie,
          ),
        ),
      if (HuyaAccountService.instance.hasCookie.value)
        _AccountSyncItem(
            label: '虎牙',
            action: 'SendHuyaAccount',
            content: SyncAccountType.credentialsEnvelope(
                accountType: SyncAccountType.huya,
                cookie: HuyaAccountService.instance.cookie)),
      if (XiaohongshuAccountService.instance.hasCookie.value)
        _AccountSyncItem(
          label: "小红书",
          action: "SendXiaohongshuAccount",
          content: SyncAccountType.credentialsEnvelope(
            accountType: SyncAccountType.xiaohongshu,
            cookie: XiaohongshuAccountService.instance.cookie,
          ),
        ),
    ];
    if (items.isEmpty) {
      SmartDialog.showToast("本机没有已配置的登录信息");
      return;
    }

    if (!await Utils.showAlertDialog(
        '将向房间内设备发送${items.map((item) => item.label).join('、')}的登录凭据，是否继续？',
        title: '发送账号')) {
      return;
    }

    final failed = <String>[];
    try {
      SyncProgressDialog.show(
        SyncProgress(stage: "发送登录信息", current: 0, total: items.length),
      );
      for (var index = 0; index < items.length; index++) {
        final item = items[index];
        SyncProgressDialog.update(SyncProgress(
          stage: "发送登录信息",
          current: index,
          total: items.length,
          message: "正在发送${item.label}",
        ));
        try {
          final response = await signalR.sendContent(
            roomName: currentRoomId.value,
            action: item.action,
            overlay: true,
            content: json.encode(item.content),
          );
          if (!response.isSuccess) {
            failed.add("${item.label}（${response.message}）");
          }
        } catch (e) {
          failed.add(item.label);
          Log.w("房间${item.label}账号发送失败：${e.runtimeType}");
        }
      }
      SyncProgressDialog.update(SyncProgress(
        stage: "发送登录信息",
        current: items.length,
        total: items.length,
      ));
      if (failed.isEmpty) {
        SmartDialog.showToast("已发送 ${items.length} 个平台的登录信息");
      } else {
        SmartDialog.showToast(
          "已发送 ${items.length - failed.length} 个平台，失败：${failed.join("、")}",
        );
      }
    } catch (e) {
      SmartDialog.showToast("同步登录信息失败：${exceptionToString(e)}");
      Log.logPrint(e);
    } finally {
      SyncProgressDialog.dismiss();
    }
  }

  Future<void> showQRInfo() async {
    if (!hasValidRoomId) {
      SmartDialog.showToast("房间号还未创建完成");
      return;
    }
    if (IosPanel.available) {
      final result = await IosPanel.show(
        title: '房间信息',
        kind: 'form',
        cancel: '关闭',
        items: [
          {
            'kind': 'qr',
            'id': 'room',
            'label': '同步房间二维码',
            'value': currentRoomId.value,
            'subtitle': '请使用其他 Simple Live 客户端扫描二维码，建立连接后可选择需要同步的数据。'
          }
        ],
      );
      if (result.handled || isClosed) return;
    }
    Utils.showBottomSheet(
      title: "房间信息",
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: currentRoomId.value,
              version: QrVersions.auto,
              backgroundColor: Colors.white,
              padding: AppStyle.edgeInsetsA12,
              size: 200,
            ),
            AppStyle.vGap24,
            Text(
              currentRoomId.value,
              textAlign: TextAlign.center,
              style: Get.textTheme.titleLarge,
            ),
            const Text(
              "请使用其他Simple Live客户端扫描上方二维码\n建立连接后可选择需要同步的数据",
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  @override
  void onClose() {
    _accountGeneration++;
    _inbox.clear();
    _timer?.cancel();
    _roomDestroyedSubscription?.cancel();
    _roomUserUpdatedSubscription?.cancel();
    _onFavoriteSubscription?.cancel();
    _onHistorySubscription?.cancel();
    _onShieldWordSubscription?.cancel();
    _onBiliAccountSubscription?.cancel();
    _onDouyinAccountSubscription?.cancel();
    _onKuaishouAccountSubscription?.cancel();
    _onDouyuAccountSubscription?.cancel();
    _onHuyaAccountSubscription?.cancel();
    _onXiaohongshuAccountSubscription?.cancel();
    signalR.dispose();
    super.onClose();
  }
}

class _AccountSyncItem {
  const _AccountSyncItem({
    required this.label,
    required this.action,
    required this.content,
  });

  final String label;
  final String action;
  final Map<String, Object?> content;
}
