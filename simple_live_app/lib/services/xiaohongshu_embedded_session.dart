import 'dart:async';
import 'dart:collection';
import 'dart:ui';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_desktop/simple_live_desktop.dart';

Future<void> prepareXiaohongshuCookies(String cookie) async {
  for (final part in cookie.split(';')) {
    final separator = part.indexOf('=');
    if (separator <= 0) continue;
    await CookieManager.instance().setCookie(
      url: WebUri(XiaohongshuSite.webBaseUrl),
      name: part.substring(0, separator).trim(),
      value: part.substring(separator + 1).trim(),
      domain: '.xiaohongshu.com',
      path: '/',
      isSecure: true,
    );
  }
}

/// The PC viewing page virtualizes chat rows. Give it a real viewport in the
/// iOS view hierarchy, separate from the shared 1x1 H5 request page.
class XiaohongshuIosChatFactory implements XiaohongshuDesktopWebSessionFactory {
  const XiaohongshuIosChatFactory(this.userAgent);

  final String userAgent;

  @override
  Future<XiaohongshuDesktopWebSession> create({
    required String initialUrl,
    required String cookie,
    required void Function(dynamic message) onMessage,
  }) async {
    await prepareXiaohongshuCookies(cookie);
    final session = _IosChatSession();
    session.view = HeadlessInAppWebView(
      initialSize: const Size(1280, 800),
      initialUrlRequest: URLRequest(url: WebUri(initialUrl)),
      initialSettings: InAppWebViewSettings(
        userAgent: userAgent,
        mediaPlaybackRequiresUserGesture: true,
        javaScriptCanOpenWindowsAutomatically: false,
        allowsPictureInPictureMediaPlayback: false,
        contentBlockers: [
          ContentBlocker(
            trigger: ContentBlockerTrigger(
              urlFilter: '.*',
              resourceType: [ContentBlockerTriggerResourceType.MEDIA],
            ),
            action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
          ),
        ],
      ),
      initialUserScripts: UnmodifiableListView([
        UserScript(
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          source:
              'HTMLMediaElement.prototype.play = function() { return Promise.resolve(); };',
        ),
      ]),
      onWebViewCreated: (controller) {
        controller.addJavaScriptHandler(
          handlerName: 'XiaohongshuBridge',
          callback: (args) {
            if (!session.closed && args.isNotEmpty) onMessage(args.first);
            return null;
          },
        );
      },
      shouldOverrideUrlLoading: (_, action) async =>
          XiaohongshuDesktopWebviewWindowFactory.isAllowedNavigation(
                  '${action.request.url}')
              ? NavigationActionPolicy.ALLOW
              : NavigationActionPolicy.CANCEL,
      onPermissionRequest: (_, request) async => PermissionResponse(
          resources: request.resources, action: PermissionResponseAction.DENY),
      onLoadStop: (controller, url) {
        if (!session.ready.isCompleted) session.ready.complete(controller);
      },
      onWebContentProcessDidTerminate: (_) => session.terminate(),
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true) session.terminate();
      },
    );
    await session.view.run();
    return session;
  }
}

class _IosChatSession implements XiaohongshuDesktopWebSession {
  late final HeadlessInAppWebView view;
  final ready = Completer<InAppWebViewController?>();
  bool closed = false;
  bool terminated = false;

  void terminate() {
    terminated = true;
    if (!ready.isCompleted) ready.complete(null);
  }

  @override
  Future<void> evaluateJavaScript(String script) async {
    final controller = await ready.future;
    if (closed) throw CoreCancelledError();
    if (terminated || controller == null) {
      throw CoreError('小红书聊天网页已关闭', kind: CoreErrorKind.network);
    }
    await controller.evaluateJavascript(source: script);
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    terminate();
    await view.dispose();
  }
}
