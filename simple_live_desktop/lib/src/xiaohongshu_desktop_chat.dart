import 'dart:async';
import 'dart:convert';

import 'package:simple_live_core/simple_live_core.dart';
import 'xiaohongshu_desktop_web_session_host.dart';

/// Reads the comments already rendered by the public desktop viewing page.
/// Each virtualized chat list belongs to exactly one room and one WebView.
class XiaohongshuDesktopChat {
  XiaohongshuDesktopChat(this.factory, this.cookie, this.timeout);

  final XiaohongshuDesktopWebSessionFactory factory;
  final String Function() cookie;
  final Duration timeout;
  final _rooms = <String, _ChatRoom>{};

  Future<dynamic> read(String roomId) async {
    if (XiaohongshuSite.normalizeRoomId(roomId) != roomId) {
      throw CoreError('小红书房间号无效', kind: CoreErrorKind.response);
    }
    final room = _rooms.putIfAbsent(roomId, () => _ChatRoom(roomId));
    try {
      return await room.read(factory, cookie).timeout(timeout);
    } catch (error) {
      if (identical(_rooms[roomId], room)) await release(roomId);
      if (error is TimeoutException) {
        throw CoreError('小红书聊天区加载超时', kind: CoreErrorKind.network);
      }
      rethrow;
    }
  }

  Future<void> release(String roomId) async {
    await _rooms.remove(roomId)?.close();
  }

  Future<void> reset() async {
    await Future.wait(_rooms.keys.toList().map(release));
  }
}

class _ChatRoom {
  _ChatRoom(this.roomId);
  final String roomId;
  XiaohongshuDesktopWebSession? _session;
  Completer<dynamic>? _pending;
  int _sequence = 0;
  bool _closed = false;

  Future<dynamic> read(
      XiaohongshuDesktopWebSessionFactory factory, String Function() cookie) {
    final pending = _pending;
    if (pending != null) return pending.future;
    final reply = _pending = Completer<dynamic>();
    final id = 'chat:${++_sequence}';
    _evaluate(factory, cookie, id).catchError((Object error) {
      if (!reply.isCompleted) reply.completeError(error);
    });
    return reply.future.whenComplete(() => _pending = null);
  }

  Future<void> _evaluate(XiaohongshuDesktopWebSessionFactory factory,
      String Function() cookie, String id) async {
    final session = _session ??
        await factory.create(
          initialUrl: '${XiaohongshuSite.webBaseUrl}/livestream/$roomId',
          cookie: cookie(),
          onMessage: _receive,
        );
    if (_closed) {
      await session.close();
      return;
    }
    _session = session;
    await session.evaluateJavaScript(buildDesktopChatScript(roomId, id));
  }

  void _receive(dynamic message) {
    final reply = _pending;
    if (_closed || reply == null || reply.isCompleted) return;
    try {
      final value = message is String ? jsonDecode(message) : message;
      if (value is! Map || value['id'] != 'chat:$_sequence') return;
      if (value['ok'] == true) {
        reply.complete(value['data']);
      } else {
        reply.completeError(CoreError('小红书网页聊天区不可用',
            statusCode: value['status'] == 401 ? 401 : 406,
            kind: CoreErrorKind.response));
      }
    } on FormatException {
      // Ignore unrelated page messages.
    }
  }

  Future<void> close() async {
    _closed = true;
    final reply = _pending;
    if (reply != null && !reply.isCompleted) {
      reply.completeError(CoreCancelledError());
    }
    await _session?.close();
  }
}

String buildDesktopChatScript(String roomId, String id) {
  final payload = jsonEncode({'roomId': roomId, 'id': id});
  return '''(function() {
    const args = $payload;
    const matchesRoom = () => location.origin === 'https://www.xiaohongshu.com' &&
      location.pathname === '/livestream/' + args.roomId;
    function send(value) {
      const message = JSON.stringify({id: args.id, ...value});
      if (window.chrome && window.chrome.webview) {
        window.chrome.webview.postMessage(message);
      } else if (window.flutter_inappwebview) {
        window.flutter_inappwebview.callHandler('XiaohongshuBridge', message);
      } else {
        window.webkit.messageHandlers.XiaohongshuBridge.postMessage(message);
      }
    }
    const started = Date.now();
    function read() {
      if (!matchesRoom()) return send({ok:false});
      const chat = document.querySelector('.live-chat');
      if (!chat?.querySelector('.chat-area')) {
        if (Date.now() - started < 12000) return setTimeout(read, 300);
        return send({ok:false});
      }
      let state = window.__simpleLiveChat;
      if (!state || state.chat !== chat) {
        if (state) state.observer.disconnect();
        const queue = [];
        const seen = new Set();
        function collect() {
          if (!matchesRoom()) return;
          for (const row of chat.querySelectorAll('.virtual-list-item')) {
            const desc = row.querySelector('.msg-content > .content')?.innerText?.trim();
            const nickname = row.querySelector('.msg-content > .nickname')?.innerText?.trim();
            if (!desc || !nickname) continue;
            const key = row.getAttribute('custom-key') || '';
            const fingerprint = key || JSON.stringify([nickname, desc]);
            if (seen.has(fingerprint)) continue;
            seen.add(fingerprint);
            if (seen.size > 1000) seen.delete(seen.values().next().value);
            queue.push({id: key, desc, profile: {nickname}});
            if (queue.length > 500) queue.shift();
          }
        }
        const observer = new MutationObserver(collect);
        observer.observe(chat, {childList:true, subtree:true, characterData:true});
        state = window.__simpleLiveChat = {chat, queue, observer, collect};
      }
      state.collect();
      const data = {comments: state.queue.splice(0), nextRequestInterval: 2000};
      for (const tab of document.querySelectorAll('.xhs-multi-tab-header-tab-item')) {
        const count = tab.innerText?.trim().match(/^在线人数\\s*·\\s*([\\d.,万千wW+]+)\$/);
        if (count) data.displayViewerCount = count[1];
      }
      send({ok:true, data});
    }
    read();
  })();''';
}
