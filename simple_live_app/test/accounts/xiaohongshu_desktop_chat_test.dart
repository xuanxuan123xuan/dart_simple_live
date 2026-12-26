import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_desktop/simple_live_desktop.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Page implements XiaohongshuDesktopWebSession {
  _Page(this.receive);
  final void Function(dynamic) receive;
  String? request;
  bool closed = false;

  @override
  Future<void> evaluateJavaScript(String script) async {
    request = jsonDecode(
        RegExp(r'const args = (.*);').firstMatch(script)!.group(1)!)['id'];
  }

  void reply() => receive({
        'id': request,
        'ok': true,
        'data': {'comments': []}
      });

  @override
  Future<void> close() async => closed = true;
}

class _Factory implements XiaohongshuDesktopWebSessionFactory {
  final pages = <_Page>[];
  Completer<void>? pending;

  @override
  Future<XiaohongshuDesktopWebSession> create({
    required String initialUrl,
    required String cookie,
    required void Function(dynamic message) onMessage,
  }) async {
    final page = _Page(onMessage);
    pages.add(page);
    await pending?.future;
    return page;
  }
}

void main() {
  const room = '123456789';
  const second = '223456789';
  late _Factory factory;
  late XiaohongshuDesktopChat chat;

  setUp(() {
    factory = _Factory();
    chat =
        XiaohongshuDesktopChat(factory, () => '', const Duration(seconds: 2));
    addTearDown(chat.reset);
  });

  test('coalesces reads within one room and isolates a pending second room',
      () async {
    final a = chat.read(room);
    final duplicate = chat.read(room);
    final b = chat.read(second);
    await Future<void>.delayed(Duration.zero);
    expect(factory.pages, hasLength(2));
    final first = factory.pages.first;
    final other = factory.pages.last;
    first.reply();
    expect(await a, await duplicate);
    await chat.release(room);
    expect(first.closed, isTrue);
    expect(other.closed, isFalse);
    other.reply();
    expect(await b, isMap);
    final late = chat.read(second);
    final cancelled = expectLater(late, throwsA(isA<CoreCancelledError>()));
    await chat.reset();
    other.reply();
    await cancelled;
    expect(other.closed, isTrue);
  });

  test('disposes a browser that finishes opening after cancellation', () async {
    factory.pending = Completer<void>();
    final cancelled =
        expectLater(chat.read(room), throwsA(isA<CoreCancelledError>()));
    await chat.release(room);
    await cancelled;
    factory.pending!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(factory.pages.single.closed, isTrue);
    expect(factory.pages.single.request, isNull);
  });

  test(
      'observes new comments between reads, skips gifts and rejects a different room',
      () async {
    final script = buildDesktopChatScript(room, 'chat:1');
    final result = await Process.run(
        'node',
        [
          '-e',
          '''
      const replies = [];
      const location = {origin:'https://www.xiaohongshu.com', pathname:'/livestream/$room'};
      const window = {chrome:{webview:{postMessage(value){ replies.push(JSON.parse(value)); }}}};
      let changed;
      class MutationObserver {
        constructor(callback){changed=callback;}
        observe(){}
      }
      const row = (id, body) => ({
        getAttribute(){return id},
        querySelector(selector){
          if (selector.endsWith('.nickname')) return {innerText:'User'};
          if (selector.endsWith('.content') && body) return {innerText:body};
          return null;
        }
      });
      const rows = [row('gift', null), row('1','first')];
      const chat = {querySelector:()=>true, querySelectorAll:()=>rows};
      const document = {
        querySelector:()=>chat,
        querySelectorAll:()=>[{innerText:'在线人数 · 1.2万'}]
      };
      $script
      rows.push(row('2','second'));
      changed();
      rows.pop();
      $script
      $script
      location.pathname = '/livestream/$second';
      $script
      process.stdout.write(JSON.stringify(replies));
    '''
        ],
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final replies = jsonDecode(result.stdout as String) as List;
    final pages = replies
        .take(3)
        .map((value) => XiaohongshuInteractionPage.fromResponse(value))
        .toList();
    expect(pages.first.viewerCount, 12000);
    expect(pages.expand((p) => p.comments).map((c) => c.id), ['1', '2']);
    expect(pages.last.comments, isEmpty);
    expect(replies.last['ok'], isFalse);
  });
}
