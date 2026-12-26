import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_desktop/simple_live_desktop.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/app/sites.dart';

/// The Windows viewing page supplies comments only. Room metadata and video
/// remain independent of WebView2, including on devices without the runtime.
class XiaohongshuWindowsChatService extends GetxService
    with WidgetsBindingObserver
    implements XiaohongshuRequestBridge, XiaohongshuSessionLifecycle {
  XiaohongshuWindowsChatService({
    XiaohongshuSite? site,
    XiaohongshuDesktopWebSessionFactory factory =
        const XiaohongshuDesktopWebviewWindowFactory(),
  }) : _site = site ??
            Sites.allSites[Constant.kXiaohongshu]!.liveSite as XiaohongshuSite {
    _chat = XiaohongshuDesktopChat(
        factory, () => _site.cookie, const Duration(seconds: 35));
  }

  final XiaohongshuSite _site;
  late final XiaohongshuDesktopChat _chat;
  bool _closed = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _site.interactionBridge = this;
  }

  @override
  Future<dynamic> request({
    required String method,
    required String path,
    Map<String, dynamic>? query,
    dynamic body,
  }) async {
    if (_closed) throw CoreCancelledError();
    final roomId = query?['roomId'];
    if (method != 'GET' ||
        path != XiaohongshuSite.interactionPath ||
        body != null ||
        roomId is! String) {
      throw CoreError('小红书评论请求无效', kind: CoreErrorKind.response);
    }
    try {
      return await _chat.read(roomId);
    } on CoreError {
      rethrow;
    } catch (_) {
      // Platform exceptions may contain native paths or page data.
      throw CoreError('小红书网页聊天区不可用', kind: CoreErrorKind.response);
    }
  }

  @override
  Future<void> releaseRoom(String roomId) => _chat.release(roomId);

  Future<void> reset() async {
    try {
      await _chat.reset();
    } catch (_) {
      // Native window teardown must not block account changes or app exit.
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    _closed = true;
    await reset();
    return AppExitResponse.exit;
  }

  @override
  void onClose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_site.interactionBridge, this)) {
      _site.interactionBridge = null;
    }
    unawaited(reset());
    super.onClose();
  }
}
