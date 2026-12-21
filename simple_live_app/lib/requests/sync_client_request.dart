import 'package:simple_live_app/models/sync_account_type.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/requests/http_client.dart';
import 'package:simple_live_app/services/sync_service.dart';

class SyncClientRequest {
  Future<SyncClientInfoModel> getClientInfo(SyncClinet client) async {
    var url = "http://${client.address}:${client.port}/info";
    var data = await HttpClient.instance.getJson(url);

    return SyncClientInfoModel.fromJson(data);
  }

  Future<bool> syncFollow(
    SyncClinet client,
    dynamic body, {
    bool overlay = false,
    Map<String, String> extraQueryParameters = const {},
  }) async {
    var url = "http://${client.address}:${client.port}/sync/follow";
    var data = await HttpClient.instance.postJson(
      url,
      data: body,
      queryParameters: {
        'overlay': overlay ? '1' : '0',
        ...extraQueryParameters,
      },
    );

    if (data["status"]) {
      return true;
    } else {
      throw data["message"];
    }
  }

  Future<bool> syncTag(
    SyncClinet client,
    dynamic body, {
    bool overlay = false,
    Map<String, String> extraQueryParameters = const {},
  }) async {
    var url = "http://${client.address}:${client.port}/sync/tag";
    var data = await HttpClient.instance.postJson(
      url,
      data: body,
      queryParameters: {
        'overlay': overlay ? '1' : '0',
        ...extraQueryParameters,
      },
    );

    if (data["status"]) {
      return true;
    } else {
      throw data["message"];
    }
  }

  Future<bool> syncHistory(
    SyncClinet client,
    dynamic body, {
    bool overlay = false,
    Map<String, String> extraQueryParameters = const {},
  }) async {
    var url = "http://${client.address}:${client.port}/sync/history";
    var data = await HttpClient.instance.postJson(
      url,
      data: body,
      queryParameters: {
        'overlay': overlay ? '1' : '0',
        ...extraQueryParameters,
      },
    );

    if (data["status"]) {
      return true;
    } else {
      throw data["message"];
    }
  }

  Future<bool> syncBlockedWord(
    SyncClinet client,
    dynamic body, {
    bool overlay = false,
    Map<String, String> extraQueryParameters = const {},
  }) async {
    var url = "http://${client.address}:${client.port}/sync/blocked_word";
    var data = await HttpClient.instance.postJson(
      url,
      data: body,
      queryParameters: {
        'overlay': overlay ? '1' : '0',
        ...extraQueryParameters,
      },
    );

    if (data["status"]) {
      return true;
    } else {
      throw data["message"];
    }
  }

  Future<String> syncProfile(
    SyncClinet client,
    dynamic body, {
    bool overlay = false,
  }) async {
    var url = "http://${client.address}:${client.port}/sync/profile";
    var data = await HttpClient.instance.postJson(
      url,
      data: body,
      sensitive: true,
      queryParameters: {
        'overlay': overlay ? '1' : '0',
      },
    );

    if (data["status"]) {
      return data["message"]?.toString() ?? "success";
    } else {
      throw data["message"];
    }
  }

  Future<bool> syncBiliAccount(SyncClinet client, String cookie) =>
      _syncAccount(client, SyncAccountType.bilibili, cookie);

  Future<bool> syncDouyinAccount(SyncClinet client, String cookie) =>
      _syncAccount(client, SyncAccountType.douyin, cookie);

  Future<bool> syncHuyaAccount(SyncClinet client, String cookie) =>
      _syncAccount(client, SyncAccountType.huya, cookie);

  Future<bool> syncDouyuAccount(SyncClinet client, String cookie) =>
      _syncAccount(client, SyncAccountType.douyu, cookie);

  Future<bool> syncXiaohongshuAccount(SyncClinet client, String cookie) =>
      _syncAccount(client, SyncAccountType.xiaohongshu, cookie);

  Future<bool> _syncAccount(
      SyncClinet client, String type, String cookie) async {
    try {
      final data = await HttpClient.instance.postJson(
        "http://${client.address}:${client.port}/sync/account/$type",
        data: {"cookie": cookie},
        sensitive: true,
      );
      if (data is Map && data["status"] == true) return true;
    } catch (_) {
      // Transport errors can contain the submitted request body.
    }
    throw StateError("账号同步失败");
  }
}
