import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/bulk_data_import_service.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/huya_account_service.dart';
import 'package:simple_live_app/services/douyin_account_service.dart';
import 'package:simple_live_app/services/xiaohongshu_account_service.dart';
import 'package:simple_live_app/services/xiaohongshu_discovery_lan_relay.dart';
import 'package:simple_live_app/services/xiaohongshu_web_session_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';
import 'package:simple_live_app/widgets/sync_progress_dialog.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:udp/udp.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:uuid/uuid.dart';

class SyncService extends GetxService {
  static SyncService get instance => Get.find<SyncService>();
  static bool get supportsXiaohongshuDiscoveryRelay =>
      (Platform.isAndroid || Platform.isIOS || GetPlatform.isDesktop) &&
      XiaohongshuWebSessionService.isSupported;

  UDP? udp;
  RxList<SyncClinet> scanClients = <SyncClinet>[].obs;
  static const int udpPort = 23235;
  static const int httpPort = 23234;
  DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
  NetworkInfo networkInfo = NetworkInfo();
  HttpServer? server;
  late final XiaohongshuDiscoveryLanRelay _xiaohongshuDiscoveryRelay =
      XiaohongshuDiscoveryLanRelay(
    categorySource:
        Sites.allSites[Constant.kXiaohongshu]!.liveSite as XiaohongshuSite,
    requestDiscovery: (
        {required String path, Map<String, dynamic> query = const {}}) {
      if (!Get.isRegistered<XiaohongshuWebSessionService>()) {
        throw StateError('小红书发现会话不可用');
      }
      return XiaohongshuWebSessionService.instance.requestDiscovery(
        path: path,
        query: query,
      );
    },
    isAvailable: () =>
        httpRunning.value &&
        Get.isRegistered<XiaohongshuWebSessionService>() &&
        supportsXiaohongshuDiscoveryRelay,
  );
  var ipAddress = "".obs;
  var httpRunning = false.obs;
  var httpErrorMsg = "".obs;
  var udpRunning = false.obs;
  var udpErrorMsg = "".obs;

  var deviceId = "";

  @override
  void onInit() {
    Log.d('TVService init');
    deviceId = (const Uuid().v4()).split('-').first;
    listenUDP();
    initServer();
    super.onInit();
  }

  /// 监听其他端UDP广播的回复
  void listenUDP() async {
    try {
      udp = await UDP.bind(Endpoint.any(port: const Port(udpPort)));
      udpRunning.value = true;
      udpErrorMsg.value = "";
      udp!.asStream().listen(
        listenUdp,
        onError: (Object e, StackTrace stackTrace) {
          udpRunning.value = false;
          udpErrorMsg.value = _formatPortError(e, udpPort, "UDP发现服务");
          Log.e("UDP discovery stream failed: $e", stackTrace);
        },
      );
    } catch (e) {
      udpRunning.value = false;
      udpErrorMsg.value = _formatPortError(e, udpPort, "UDP发现服务");
      Log.e("UDP discovery bind failed: $e", StackTrace.current);
    }
  }

  void listenUdp(Datagram? datagram) {
    var str = String.fromCharCodes(datagram!.data);
    Log.i("Received: $str from ${datagram.address}:${datagram.port}");
    if (str.startsWith('{') && str.endsWith('}')) {
      var data = json.decode(str);
      //如果是自己的广播，就不处理
      if (data['id'] == deviceId) {
        return;
      }
      //处理Hello的广播
      if (data["type"] == "hello") {
        //如果http服务已经启动，就回复自己的信息
        if (httpRunning.value) {
          sendInfo();
        }
        return;
      }
      // 处理其他端的广播
      // 地址直接从datagram中获取，能收到回复说明地址是可以连通的
      var address = datagram.address.address;
      //检查是否已经存在
      var index =
          scanClients.indexWhere((element) => element.address == address);
      if (index == -1) {
        scanClients.add(
          SyncClinet(
            id: data['id'],
            name: data['name'],
            address: address,
            port: httpPort,
            type: data['type'],
          ),
        );
      }
    }
  }

  /// 发送UDP广播至其他端
  void sendHello() async {
    if (udp == null || !udpRunning.value) {
      Log.w("Skip UDP hello broadcast: ${udpErrorMsg.value}");
      return;
    }
    await udp!.send(
      json.encode({
        "id": deviceId,
        "type": "hello",
      }).codeUnits,
      Endpoint.broadcast(
        port: const Port(udpPort),
      ),
    );
    Log.i("send udp: hello");
  }

  /// UDP广播自身信息
  void sendInfo() async {
    if (udp == null || !udpRunning.value) {
      Log.w("Skip UDP info broadcast: ${udpErrorMsg.value}");
      return;
    }
    //var ip = await getLocalIP();

    var name = await getDeviceName();

    var data = {
      "id": deviceId,
      "type": Platform.operatingSystem,
      //'version': Utils.packageInfo.version,
      "name": name,
      //"address": ip,
      //"port": httpPort,
    };

    await udp!.send(
      json.encode(data).codeUnits,
      Endpoint.broadcast(
        port: const Port(udpPort),
      ),
    );
    Log.i("send udp info: $data");
  }

  Future<String> getDeviceName() async {
    var name = "SimpleLive-${Platform.operatingSystem}";
    if (Platform.isAndroid) {
      var info = await deviceInfo.androidInfo;
      name = info.model;
    } else if (Platform.isIOS) {
      var info = await deviceInfo.iosInfo;
      name = info.name;
    } else if (Platform.isMacOS) {
      var info = await deviceInfo.macOsInfo;
      name = info.computerName;
    } else if (Platform.isLinux) {
      var info = await deviceInfo.linuxInfo;
      name = info.name;
    } else if (Platform.isWindows) {
      var info = await deviceInfo.windowsInfo;
      name = info.userName;
    }
    return name;
  }

  void refreshClients() {
    scanClients.clear();
    sendHello();
  }

  /// 读取本地IP
  /// - 如果是wifi，直接获取wifi的IP
  /// - 如果是有线，获取所有的IP，找到全部的IP
  Future<String> getLocalIP() async {
    String? ip = "";
    try {
      ip = await networkInfo.getWifiIP();
    } catch (e) {
      Log.logPrint(e);
    }
    try {
      if (ip == null || ip.isEmpty) {
        var interfaces = await NetworkInterface.list();
        var ipList = <String>[];
        for (var interface in interfaces) {
          for (var addr in interface.addresses) {
            if (addr.type.name == 'IPv4' &&
                !addr.address.startsWith('127') &&
                !addr.isMulticast &&
                !addr.isLoopback) {
              ipList.add(addr.address);
              break;
            }
          }
        }
        ip = ipList.join(';');
      }
    } catch (e) {
      Log.logPrint(e);
    }
    return ip ?? "";
  }

  Future<List<String>> getLanIPv4Addresses() async {
    final addresses = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (_isPrivateLanIPv4(address.address) &&
              !address.isMulticast &&
              !address.isLoopback) {
            addresses.add(address.address);
          }
        }
      }
    } catch (_) {
      for (final address in ipAddress.value.split(';')) {
        final candidate = address.trim();
        if (_isPrivateLanIPv4(candidate)) addresses.add(candidate);
      }
    }
    if (addresses.isEmpty) {
      try {
        final wifiAddress = await networkInfo.getWifiIP();
        if (wifiAddress != null && _isPrivateLanIPv4(wifiAddress)) {
          addresses.add(wifiAddress);
        }
      } catch (_) {
        // Address discovery is best-effort; the screen explains an empty list.
      }
    }
    final result = addresses.toList()..sort();
    return result;
  }

  static bool _isPrivateLanIPv4(String address) {
    final parts = address.split('.');
    if (parts.length != 4) return false;
    final octets = parts.map(int.tryParse).toList();
    if (octets.any((value) => value == null || value < 0 || value > 255)) {
      return false;
    }
    final first = octets[0]!;
    final second = octets[1]!;
    return first == 10 ||
        (first == 172 && second >= 16 && second <= 31) ||
        (first == 192 && second == 168);
  }

  String startXiaohongshuDiscoveryRelay() => _xiaohongshuDiscoveryRelay.start();

  void setXiaohongshuDiscoveryPageVisible(bool visible) =>
      _xiaohongshuDiscoveryRelay.setPageVisible(visible);

  void setXiaohongshuDiscoveryForeground(bool foreground) =>
      _xiaohongshuDiscoveryRelay.setForeground(foreground);

  void stopXiaohongshuDiscoveryRelay() => _xiaohongshuDiscoveryRelay.stop();

  /// 初始化HTTP服务
  void initServer() async {
    try {
      var serverRouter = Router();
      serverRouter.get('/', _helloRequest);
      serverRouter.get('/info', _infoRequest);
      serverRouter.post('/sync/follow', _syncFollowUserReuqest);
      serverRouter.post('/sync/tag', _syncFollowUserTagRequest);
      serverRouter.post('/sync/history', _syncHistoryReuqest);
      serverRouter.post('/sync/blocked_word', _syncBlockedWordReuqest);
      serverRouter.post('/sync/profile', _syncProfileReuqest);
      serverRouter.post('/sync/account/bilibili', _syncBiliAccountReuqest);
      serverRouter.post('/sync/account/douyin', _syncDouyinAccountReuqest);
      serverRouter.post('/sync/account/douyu', _syncDouyuAccountRequest);
      serverRouter.post('/sync/account/huya', _syncHuyaAccountRequest);
      serverRouter.post(
        '/sync/account/xiaohongshu',
        _syncXiaohongshuAccountRequest,
      );
      if (supportsXiaohongshuDiscoveryRelay) {
        serverRouter.get(
          XiaohongshuDiscoveryLanRelay.categoriesPath,
          _xiaohongshuDiscoveryRelay.categoriesRequest,
        );
        serverRouter.get(
          XiaohongshuDiscoveryLanRelay.roomsPath,
          _xiaohongshuDiscoveryRelay.roomsRequest,
        );
      }
      server = await shelf_io.serve(
        serverRouter,
        InternetAddress.anyIPv4,
        httpPort,
      );

      // Enable content compression
      server!.autoCompress = true;

      httpRunning.value = true;

      var ip = await getLocalIP();
      ipAddress.value = ip;

      Log.d('Serving at http://$ip:${server!.port}');
    } catch (e) {
      httpRunning.value = false;
      httpErrorMsg.value = _formatPortError(e, httpPort, "HTTP同步服务");
      Log.e("HTTP sync server bind failed: $e", StackTrace.current);
    }
  }

  String get lanErrorMsg {
    final messages = <String>[
      if (httpErrorMsg.value.trim().isNotEmpty) httpErrorMsg.value,
      if (udpErrorMsg.value.trim().isNotEmpty) udpErrorMsg.value,
    ];
    return messages.join("；");
  }

  String _formatPortError(Object error, int port, String serviceName) {
    final text = error.toString();
    final lower = text.toLowerCase();
    if (text.contains("10048") ||
        lower.contains("address already in use") ||
        lower.contains("failed to create server socket") ||
        lower.contains("only one usage of each socket address")) {
      return "$port 端口已被占用，请关闭其他 Simple Live / TV-Windows 窗口后重试";
    }
    return "$serviceName启动失败：$text";
  }

  /// 测试服务能否正常访问
  shelf.Response _helloRequest(shelf.Request request) {
    return toJsonResponse({
      'status': true,
      'message': 'http server is running...',
      "version":
          'Simple Live ${Platform.operatingSystem} v${Utils.packageInfo.version}',
      "app": "Simple Live",
      "type": Platform.operatingSystem,
      "platform": Platform.operatingSystem,
    });
  }

  /// 发送自己的信息
  Future<shelf.Response> _infoRequest(shelf.Request request) async {
    var name = await getDeviceName();
    return toJsonResponse({
      "id": deviceId,
      'type': Platform.operatingSystem,
      'name': name,
      'version': Utils.packageInfo.version,
      'address': ipAddress.value,
      'port': httpPort,
      'supportedAccountTypes': const [
        'bilibili',
        'douyin',
        'kuaishou',
        'douyu',
        'huya',
        'xiaohongshu',
      ],
    });
  }

  /// 同步关注用户列表
  Future<shelf.Response> _syncFollowUserReuqest(shelf.Request request) async {
    try {
      var overlay =
          int.parse(request.requestedUri.queryParameters['overlay'] ?? '0');
      final chunk = _readSyncChunk(request);

      var body = await request.readAsString();
      SyncProgressDialog.show(_stageProgress("接收关注", chunk));
      final stopwatch = Stopwatch()..start();
      var jsonBody = json.decode(body);
      if (jsonBody is! List) {
        throw const FormatException("关注列表格式不是数组");
      }
      final result = await BulkDataImportService.importFollowUsers(
        jsonBody,
        overwrite: overlay == 1,
        onProgress: _wrapChunkProgress(chunk),
      );
      stopwatch.stop();
      Log.i(
        "本地同步关注完成：${result.logSummary} bytes=${body.length} elapsed=${stopwatch.elapsedMilliseconds}ms",
      );

      if (chunk.isLastChunk) {
        SmartDialog.showToast(
          '已同步关注用户列表（${chunk.itemTotal > 0 ? chunk.itemTotal : result.imported} 条）',
        );
        EventBus.instance.emit(Constant.kUpdateFollow, 0);
        SyncProgressDialog.dismiss();
      }
      return toJsonResponse({
        'status': true,
        'message': 'success',
      });
    } catch (e) {
      SyncProgressDialog.dismiss();
      return toJsonResponse({
        'status': false,
        'message': '同步数据格式错误或导入失败',
      });
    }
  }

  /// 同步标签列表
  Future<shelf.Response> _syncFollowUserTagRequest(
      shelf.Request request) async {
    try {
      var overlay =
          int.parse(request.requestedUri.queryParameters['overlay'] ?? '0');
      final chunk = _readSyncChunk(request);

      var body = await request.readAsString();
      SyncProgressDialog.show(_stageProgress("接收标签", chunk));
      final stopwatch = Stopwatch()..start();
      var jsonBody = json.decode(body);
      if (jsonBody is! List) {
        throw const FormatException("标签列表格式不是数组");
      }
      final result = await BulkDataImportService.importFollowTags(
        jsonBody,
        overwrite: overlay == 1,
        onProgress: _wrapChunkProgress(chunk),
      );
      stopwatch.stop();
      Log.i(
        "本地同步标签完成：${result.logSummary} bytes=${body.length} elapsed=${stopwatch.elapsedMilliseconds}ms",
      );

      if (chunk.isLastChunk) {
        SmartDialog.showToast(
          '已同步标签列表（${chunk.itemTotal > 0 ? chunk.itemTotal : result.imported} 条）',
        );
        EventBus.instance.emit(Constant.kUpdateFollow, 0);
        SyncProgressDialog.dismiss();
      }
      return toJsonResponse({
        'status': true,
        'message': 'success',
      });
    } catch (e) {
      SyncProgressDialog.dismiss();
      return toJsonResponse({
        'status': false,
        'message': '同步数据格式错误或导入失败',
      });
    }
  }

  /// 同步观看记录
  Future<shelf.Response> _syncHistoryReuqest(shelf.Request request) async {
    try {
      var overlay =
          int.parse(request.requestedUri.queryParameters['overlay'] ?? '0');
      final chunk = _readSyncChunk(request);
      var body = await request.readAsString();
      SyncProgressDialog.show(_stageProgress("接收历史", chunk));
      final stopwatch = Stopwatch()..start();
      var jsonBody = json.decode(body);
      if (jsonBody is! List) {
        throw const FormatException("历史记录格式不是数组");
      }
      final result = await BulkDataImportService.importHistories(
        jsonBody,
        overwrite: overlay == 1,
        onProgress: _wrapChunkProgress(chunk),
      );
      stopwatch.stop();
      Log.i(
        "本地同步历史完成：${result.logSummary} bytes=${body.length} elapsed=${stopwatch.elapsedMilliseconds}ms",
      );

      if (chunk.isLastChunk) {
        SmartDialog.showToast(
          '已同步观看记录（${chunk.itemTotal > 0 ? chunk.itemTotal : result.imported} 条）',
        );
        EventBus.instance.emit(Constant.kUpdateHistory, 0);
        SyncProgressDialog.dismiss();
      }
      return toJsonResponse({
        'status': true,
        'message': 'success',
      });
    } catch (e) {
      SyncProgressDialog.dismiss();
      return toJsonResponse({
        'status': false,
        'message': '同步数据格式错误或导入失败',
      });
    }
  }

  /// 同步弹幕屏蔽词
  Future<shelf.Response> _syncBlockedWordReuqest(shelf.Request request) async {
    try {
      var overlay =
          int.parse(request.requestedUri.queryParameters['overlay'] ?? '0');
      final chunk = _readSyncChunk(request);
      var body = await request.readAsString();
      SyncProgressDialog.show(_stageProgress("接收屏蔽词", chunk));
      final stopwatch = Stopwatch()..start();
      var jsonBody = json.decode(body);
      if (jsonBody is! List) {
        throw const FormatException("屏蔽词格式不是数组");
      }
      final result = await BulkDataImportService.importShieldValues(
        jsonBody,
        overwrite: overlay == 1,
        onProgress: _wrapChunkProgress(chunk),
      );
      stopwatch.stop();
      Log.i(
        "本地同步屏蔽词完成：${result.logSummary} bytes=${body.length} elapsed=${stopwatch.elapsedMilliseconds}ms",
      );
      if (chunk.isLastChunk) {
        SmartDialog.showToast(
          '已同步弹幕屏蔽词（${chunk.itemTotal > 0 ? chunk.itemTotal : result.imported} 条）',
        );
        SyncProgressDialog.dismiss();
      }
      return toJsonResponse({
        'status': true,
        'message': 'success',
      });
    } catch (e) {
      SyncProgressDialog.dismiss();
      return toJsonResponse({
        'status': false,
        'message': '同步数据格式错误或导入失败',
      });
    }
  }

  Future<shelf.Response> _syncProfileReuqest(shelf.Request request) async {
    try {
      final overlay =
          int.parse(request.requestedUri.queryParameters['overlay'] ?? '0');
      final body = await request.readAsString();
      final package = jsonDecode(body);
      if (package is! Map) throw const FormatException('配置包格式无效');
      final accounts = package['accounts'];
      final legacy = package['settings'] ?? package['config'];
      final containsAccounts = (accounts is Map &&
              accounts['items'] is List &&
              (accounts['items'] as List).isNotEmpty) ||
          (legacy is Map &&
              legacy.keys.any(
                  (key) => key.toString().toLowerCase().contains('cookie')));
      if (containsAccounts &&
          !await Utils.showAlertDialog('配置包包含账号登录信息。是否接收并保存？取消将停止整个导入。',
              title: '接收账号')) {
        return toJsonResponse({'status': false, 'message': '已取消导入'});
      }
      SyncProgressDialog.show(const SyncProgress(stage: "接收配置包"));
      final summary = await ProfileBackupService.instance.importProfileJson(
        body,
        options: ProfileImportOptions(accounts: containsAccounts),
        overwrite: overlay == 1,
        onProgress: SyncProgressDialog.update,
      );
      SmartDialog.showToast('已同步配置包');
      Log.i('本地同步配置包导入完成：${summary.message}');
      SyncProgressDialog.dismiss();
      return toJsonResponse({
        'status': true,
        'message': summary.message,
      });
    } catch (e) {
      SyncProgressDialog.dismiss();
      return toJsonResponse({
        'status': false,
        'message': '配置包无效或导入失败',
      });
    }
  }

  _SyncChunk _readSyncChunk(shelf.Request request) {
    final params = request.requestedUri.queryParameters;
    return _SyncChunk(
      chunkIndex: int.tryParse(params["chunkIndex"] ?? "") ?? 1,
      chunkTotal: int.tryParse(params["chunkTotal"] ?? "") ?? 1,
      itemStart: int.tryParse(params["itemStart"] ?? "") ?? 0,
      itemEnd: int.tryParse(params["itemEnd"] ?? "") ?? 0,
      itemTotal: int.tryParse(params["itemTotal"] ?? "") ?? 0,
    );
  }

  SyncProgress _stageProgress(String stage, _SyncChunk chunk) {
    final total = chunk.itemTotal > 0 ? chunk.itemTotal : chunk.chunkTotal;
    final current = chunk.itemTotal > 0 ? chunk.itemEnd : chunk.chunkIndex;
    return SyncProgress(
      stage: stage,
      current: current,
      total: total,
      message: chunk.chunkTotal > 1
          ? "接收第 ${chunk.chunkIndex}/${chunk.chunkTotal} 段"
          : stage,
    );
  }

  SyncProgressCallback _wrapChunkProgress(_SyncChunk chunk) {
    return (progress) {
      if (chunk.itemTotal <= 0) {
        SyncProgressDialog.update(progress);
        return;
      }
      final current = (chunk.itemStart + progress.current)
          .clamp(0, chunk.itemTotal)
          .toInt();
      SyncProgressDialog.update(SyncProgress(
        stage: progress.stage,
        current: current,
        total: chunk.itemTotal,
        message: "${progress.stage} $current/${chunk.itemTotal}",
      ));
    };
  }

  /// 同步哔哩哔哩账号
  Future<shelf.Response> _syncHuyaAccountRequest(shelf.Request request) async {
    if (!await Utils.showAlertDialog('是否接收并保存虎牙账号登录信息？', title: '接收账号')) {
      return toJsonResponse({'status': false, 'message': '用户取消'});
    }
    try {
      final data = json.decode(await request.readAsString());
      final cookie = data is Map ? data['cookie']?.toString() ?? '' : '';
      if (cookie.trim().isEmpty) throw const FormatException('无效凭据');
      HuyaAccountService.instance.setCookie(cookie);
      return toJsonResponse({'status': true, 'message': 'success'});
    } catch (_) {
      return toJsonResponse({'status': false, 'message': '账号数据无效'});
    }
  }

  Future<shelf.Response> _syncBiliAccountReuqest(shelf.Request request) async {
    if (!await Utils.showAlertDialog('是否接收并保存哔哩哔哩账号登录信息？', title: '接收账号')) {
      return toJsonResponse({'status': false, 'message': '用户取消'});
    }
    try {
      var body = await request.readAsString();
      Log.d('_syncBiliAccountReuqest');
      var jsonBody = json.decode(body);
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
      return toJsonResponse({
        'status': true,
        'message': 'success',
      });
    } catch (e) {
      return toJsonResponse({
        'status': false,
        'message': '账号数据无效或凭据未能保存',
      });
    }
  }

  /// 同步抖音账号
  Future<shelf.Response> _syncDouyinAccountReuqest(
      shelf.Request request) async {
    if (!await Utils.showAlertDialog('是否接收并保存抖音账号登录信息？', title: '接收账号')) {
      return toJsonResponse({'status': false, 'message': '用户取消'});
    }
    try {
      var body = await request.readAsString();
      Log.d('_syncDouyinAccountReuqest');
      var jsonBody = json.decode(body);
      if (jsonBody is! Map) {
        throw const FormatException("账号数据格式不是对象");
      }
      var cookie = jsonBody['cookie']?.toString() ?? "";
      if (cookie.isEmpty) {
        throw const FormatException("账号 Cookie 为空");
      }
      DouyinAccountService.instance.setCookie(cookie);
      SmartDialog.showToast('已同步抖音账号');
      return toJsonResponse({
        'status': true,
        'message': 'success',
      });
    } catch (e) {
      return toJsonResponse({
        'status': false,
        'message': '账号数据无效或凭据未能保存',
      });
    }
  }

  Future<shelf.Response> _syncDouyuAccountRequest(
    shelf.Request request,
  ) async {
    if (!await Utils.showAlertDialog('是否接收并保存斗鱼账号登录信息？', title: '接收账号')) {
      return toJsonResponse({'status': false, 'message': '用户取消'});
    }
    try {
      final jsonBody = json.decode(await request.readAsString());
      if (jsonBody is! Map) {
        throw const FormatException("账号数据格式不是对象");
      }
      final cookie = jsonBody['cookie']?.toString() ?? '';
      if (cookie.trim().isEmpty) {
        throw const FormatException("账号 Cookie 为空");
      }
      if (!await DouyuAccountService.instance.setCookie(cookie)) {
        throw const FormatException("斗鱼 Cookie 格式无效");
      }
      SmartDialog.showToast('已同步斗鱼账号');
      return toJsonResponse({'status': true, 'message': 'success'});
    } catch (e) {
      return toJsonResponse({
        'status': false,
        'message': '账号数据无效或凭据未能保存',
      });
    }
  }

  /// 同步小红书账号，不输出请求体以保护 Cookie。
  Future<shelf.Response> _syncXiaohongshuAccountRequest(
    shelf.Request request,
  ) async {
    if (!await Utils.showAlertDialog('是否接收并保存小红书账号登录信息？', title: '接收账号')) {
      return toJsonResponse({'status': false, 'message': '用户取消'});
    }
    try {
      final body = await request.readAsString();
      Log.d('_syncXiaohongshuAccountRequest');
      final jsonBody = json.decode(body);
      if (jsonBody is! Map) {
        throw const FormatException("账号数据格式不是对象");
      }
      final cookie = jsonBody['cookie']?.toString() ?? '';
      if (cookie.trim().isEmpty) {
        throw const FormatException("账号 Cookie 为空");
      }
      final saved = await XiaohongshuAccountService.instance.setCookie(cookie);
      if (!saved) {
        throw const FormatException("小红书 Cookie 格式无效");
      }
      SmartDialog.showToast('已同步小红书账号');
      return toJsonResponse({'status': true, 'message': 'success'});
    } catch (e) {
      return toJsonResponse({
        'status': false,
        'message': '账号数据无效或凭据未能保存',
      });
    }
  }

  shelf.Response toJsonResponse(Map<String, dynamic> data) {
    return shelf.Response.ok(
      json.encode(data),
      headers: {
        'Content-Type': 'application/json',
      },
      encoding: Encoding.getByName('utf-8'),
    );
  }

  @override
  void onClose() {
    Log.d('SyncService close');
    _xiaohongshuDiscoveryRelay.stop();
    udp?.close();
    udpRunning.value = false;
    server?.close(force: true);
    httpRunning.value = false;
    super.onClose();
  }
}

class _SyncChunk {
  final int chunkIndex;
  final int chunkTotal;
  final int itemStart;
  final int itemEnd;
  final int itemTotal;

  const _SyncChunk({
    required this.chunkIndex,
    required this.chunkTotal,
    required this.itemStart,
    required this.itemEnd,
    required this.itemTotal,
  });

  bool get isLastChunk => chunkIndex >= chunkTotal;
}

class SyncClinet {
  final String id;
  final String name;
  final String address;
  final int port;
  final String type;
  SyncClinet({
    required this.id,
    required this.name,
    required this.address,
    required this.port,
    required this.type,
  });
}
