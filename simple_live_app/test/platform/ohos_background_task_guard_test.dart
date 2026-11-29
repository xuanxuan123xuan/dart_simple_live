import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/background_playback_service.dart';

/// 「后台播放一段时间后进程被系统杀掉」的回归锁。
///
/// 三条官方要求（来自 HarmonyOS《长时任务》、后台任务 FAQ 与 bgtask-design-formula）：
/// 1. 《长时任务》：「若运行长时任务的进程后台负载持续高于所申请类型的典型负载，
///    系统会对应用进行管控，即应用退至后台会被挂起或终止」。
/// 2. 后台任务 FAQ：「系统发现应用实际上并未播放有效音频…会认为长时任务与真实
///    业务不符，进而取消长时任务并冻结应用进程」。
/// 3. bgtask-design-formula：「系统取消/暂停长时任务后不得立即再次申请」。
///
/// 这三条决定了修法形状，也就决定了这里断言什么：
/// - 必须能发现任务被系统动过手（订阅 cancel/suspend + 主动核对），否则 `running`
///   标志会一直是对的就再也不会自愈，对应断言 1、2、3。
/// - 补救必须延迟、限次数、且只在本就播放中时进行，否则补救本身会成为新的
///   违规来源，对应断言 4 与服务侧冷却测试。
/// - 退后台要把只有界面才需要的周期任务停掉以降低负载，对应断言 5。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pluginPath =
      'ohos/entry/src/main/ets/plugins/OhosBackgroundPlaybackPlugin.ets';
  const controllerPath =
      'lib/modules/live_room/live_room_controller.dart';
  const servicePath = 'lib/services/background_playback_service.dart';

  group('native side listens for the system taking the task away', () {
    final plugin = File(pluginPath).readAsStringSync();

    test('subscribes to both cancel and suspend', () {
      expect(plugin, contains("on('continuousTaskCancel'"));
      expect(plugin, contains("on('continuousTaskSuspend'"));
      // 反过来必须 off，否则插件重挂会双份回调。
      expect(plugin, contains("off('continuousTaskCancel'"));
      expect(plugin, contains("off('continuousTaskSuspend'"));
    });

    test('keeps the task id so stop can target exactly that task', () {
      // 留住 startBackgroundRunning 返回的 taskId，否则只能按包名
      // stopBackgroundRunning(context)，系统侧同时有多个任务时无从知道自己那个
      // 还在不在。
      expect(plugin, contains('notification.continuousTaskId'));
      expect(plugin, contains('stopBackgroundRunning(this.context, taskId)'));
    });

    test('verifies the task against the system ledger', () {
      expect(plugin, contains('getAllContinuousTasks(this.context, true)'));
      // 字段名是 backgroundModes（不是 bgMode）——拼错会永远判成"任务不存在"。
      expect(plugin, contains('task.backgroundModes'));
      expect(plugin, contains("'audioPlayback'"));
      expect(plugin, contains('this.running = false'));
    });

    test('reassert is delayed, capped and gated on actual playback', () {
      // 延迟：官方禁止被撤后立即重申。
      expect(plugin, contains('const REASSERT_DELAY_MS = 20000'));
      expect(plugin, contains('const REASSERT_MAX_ATTEMPTS = 3'));
      expect(plugin, contains('this.reassertAttempts >= REASSERT_MAX_ATTEMPTS'));
      // 只有"本来就在播"才允许重申：音频已停还去申请就是官方定义的假播放。
      final schedule = _bodyOf(plugin, 'private scheduleReassert(');
      expect(schedule, contains('this.lastKnownPlaying'));
      expect(schedule, contains('setTimeout('));
    });

    test('reason 5 (no AVSession) rebuilds the session instead of retrying', () {
      // SYSTEM_CANCEL_AUDIO_PLAYBACK_NOT_USE_AVSESSION = 5
      expect(plugin, contains('reason === 5'));
      expect(plugin, contains('this.retrySession()'));
    });

    test('reports the previous kill so the user can tell why it died', () {
      expect(plugin, contains('hiAppEvent.event.APP_KILLED'));
      expect(plugin, contains('hiAppEvent.addWatcher'));
      // APP_KILLED 是上次运行的历史事件，两种投递方式都要挂：条件触发和主动收。
      expect(plugin, contains('onTrigger'));
      expect(plugin, contains('onReceive'));
      expect(plugin, contains('takeNext()'));
    });

    test('streams every interrupt to Dart over an EventChannel', () {
      expect(
        plugin,
        contains("const EVENT_CHANNEL_NAME = 'simple_live/background_playback/events'"),
      );
      expect(plugin, contains('new EventChannel('));
      expect(plugin, contains("'taskInterrupt'"));
      expect(plugin, contains("'processKilled'"));
    });

    test('does not cancel the task from aboutToDisappear style teardown', () {
      // 官方 FAQ 明确把"在 aboutToDisappear 里取消长时任务"列为坑。
      expect(plugin, isNot(contains('aboutToDisappear')));
    });
  });

  group('service side stops trusting its own running flag', () {
    const channel = MethodChannel('bg_task_guard_method');
    const eventChannel = EventChannel('bg_task_guard_event');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    late MockStreamHandlerEventSink sink;
    late List<String> calls;
    late bool startShouldFail;

    BackgroundPlaybackService build({
      Duration verifyInterval = const Duration(milliseconds: 30),
      Duration startRetryInterval = const Duration(milliseconds: 600),
    }) {
      return BackgroundPlaybackService.test(
        channel: channel,
        eventChannel: eventChannel,
        // 测试里把两个节流窗口压到可测的量级，逻辑本身保持不变。
        ohosVerifyInterval: verifyInterval,
        ohosStartRetryInterval: startRetryInterval,
      );
    }

    setUp(() {
      calls = <String>[];
      startShouldFail = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'start' && startShouldFail) {
          throw PlatformException(code: 'background_start_failed');
        }
        if (call.method == 'verifyTask') {
          return <String, Object>{'audioTaskPresent': true, 'running': true};
        }
        return null;
      });
      messenger.setMockStreamHandler(
        eventChannel,
        MockStreamHandler.inline(
          onListen: (Object? _, MockStreamHandlerEventSink events) {
            sink = events;
          },
        ),
      );
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockStreamHandler(eventChannel, null);
    });

    test('a cancel event clears the flag so the next tick can re-assert',
        () async {
      // 真实场景里被撤发生在 start 之后好几分钟，冷却早过了；
      // 测试里 start 与事件相隔 0 毫秒，故把冷却设 0 只测「标志被打破」这一件事。
      final service = build(startRetryInterval: Duration.zero);
      await service.start();
      expect(calls, ['start']);

      sink.success(<String, Object?>{
        'type': 'taskInterrupt',
        'kind': 'cancel',
        'reason': 6,
        'reasonName': 'AUDIO_PLAYBACK_NOT_RUNNING',
        'reasonText': '系统判定后台没有有效音频播放',
        'taskId': 12,
        'suspended': false,
        'message': '',
        'wasRunning': true,
      });
      await Future<void>.delayed(Duration.zero);

      expect(service.taskInterruptCount, 1);
      calls.clear();
      // 系统账上任务已消失，所以播放中下一次状态上报必须把它补回来。
      await service.updatePlaybackState(playing: true);
      expect(calls, contains('start'));
    });

    test('a status event with running=false is enough to unstick the flag',
        () async {
      final service = build(startRetryInterval: Duration.zero);
      await service.start();
      calls.clear();

      sink.success(<String, Object?>{'type': 'status', 'running': false});
      await Future<void>.delayed(Duration.zero);

      calls.clear();
      await service.updatePlaybackState(playing: true);
      expect(calls, contains('start'));
    });

    test('a suspend event does not trigger an immediate re-request', () async {
      final service = build();
      await service.start();
      calls.clear();

      sink.success(<String, Object?>{
        'type': 'taskInterrupt',
        'kind': 'suspend',
        'reason': 12,
        'reasonName': 'SYSTEM_LOAD_WARNING',
        'reasonText': '后台负载偏高，任务被暂停调度',
        'taskId': 12,
        'suspended': true,
        'message': '',
        'wasRunning': true,
      });
      await Future<void>.delayed(Duration.zero);
      // 挂起不是撤回，任务还在；这里立刻 stop→start 正是官方禁止的做法。
      expect(calls, isNot(contains('stop')));
      expect(calls, isNot(contains('start')));
    });

    test('never requests a task while playback is paused', () async {
      final service = build();
      calls.clear();
      // setPlaybackState 本身照常上报（播控中心要显示暂停态），这里只保证不申请任务。
      await service.updatePlaybackState(playing: false);
      expect(calls, isNot(contains('start')));
      expect(calls, isNot(contains('verifyTask')));
    });

    test('a failed request cools down instead of hammering the system',
        () async {
      startShouldFail = true;
      final service = build();
      await expectLater(
        service.start().catchError((Object _) {}),
        completes,
      );
      expect(calls, ['start']);
      calls.clear();

      // 冷却窗口内：播放回调一路进来也不该再申请（官方禁止被撤后立即重申）。
      for (var i = 0; i < 6; i++) {
        await service.updatePlaybackState(playing: true);
      }
      expect(calls.where((String m) => m == 'start'), isEmpty);

      // 冷却过了之后，同一个服务该自己把任务补回来。
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await service.updatePlaybackState(playing: true);
      expect(calls.where((String m) => m == 'start'), hasLength(1));
    });

    test('periodically verifies a task it believes is running', () async {
      final service = build();
      await service.start();
      calls.clear();

      await service.updatePlaybackState(playing: true);
      expect(calls, contains('verifyTask'));
      calls.clear();
      // 刚核对过就再来一轮时不该重复发核对。
      await service.updatePlaybackState(playing: true);
      expect(calls, isNot(contains('verifyTask')));
    });

    test('turning off background playback stops the self-healing path',
        () async {
      final service = build();
      await service.start();
      await service.setBackgroundPlayEnabled(false);
      calls.clear();

      sink.success(<String, Object?>{'type': 'status', 'running': false});
      await Future<void>.delayed(Duration.zero);
      await service.updatePlaybackState(playing: true);
      expect(calls, isNot(contains('start')));
    });

    test('a kill record is delivered to whoever registers later', () async {
      final service = build();
      sink.success(<String, Object?>{
        'type': 'processKilled',
        'reason': 'LowMemoryKill',
        'exitMessage': 'rss=1234567',
        'eventTime': 0,
        'foreground': 0,
        'killRssKb': 1234567,
        'killPssKb': 987654,
      });
      await Future<void>.delayed(Duration.zero);

      // 冷启动阶段直播页控制器还不存在；这条 kill 信息要等注册时补投，不能丢。
      final received = <String>[];
      service.onPreviousKill = received.add;
      expect(received, hasLength(1));
      expect(received.single, contains('LowMemoryKill'));
    });
  });

  group('background load is trimmed on ohos', () {
    final controller = File(controllerPath).readAsStringSync();

    test('a single freeze gate exists and excludes recording', () {
      expect(controller, contains('_applyOhosBackgroundTimerPolicy'));
      final body = _bodyOf(controller, 'void _applyOhosBackgroundTimerPolicy(');
      expect(body, contains('if (!Utils.isOhos) return;'));
      // 录制要盯房间状态，停轮询会让录制错过收尾，所以录制中一个都不关。
      expect(body, contains('if (recording.active) return;'));
      expect(body, contains('_liveDurationTimer?.cancel();'));
      expect(body, contains('_liveEventFlowTimer?.cancel();'));
      expect(body, contains('_superChatRefreshTimer?.cancel();'));
      expect(body, contains('_onlineRefreshTimer?.cancel();'));
    });

    test('the gate is checked at every restart entry, not just on background',
        () {
      // 这四个入口加起来将近十个调用点（弹幕事件、切线路、重试都会调），
      // 只在退后台那一刻 cancel 一次挡不住后续再排。
      expect(controller, contains('_ohosBackgroundTimerFrozen'));
      for (final entry in [
        'void _restartOnlineRefreshTimer()',
        'void _restartSuperChatRefreshTimer()',
        'void _startLiveEventFlowTimer()',
        'void startLiveDurationTimer()',
      ]) {
        final body = _bodyOf(controller, entry);
        expect(body, contains('_ohosBackgroundTimerFrozen'), reason: entry);
      }
    });

    test('the freeze is applied on both lifecycle edges', () {
      final lifecycle =
          _bodyOf(controller, 'void didChangeAppLifecycleState(');
      expect(lifecycle, contains('_applyOhosBackgroundTimerPolicy(true)'));
      expect(lifecycle, contains('_applyOhosBackgroundTimerPolicy(false)'));
    });

    test('the freeze gate itself never reaches beyond ohos', () {
      // 仓库里文件行尾混用 CRLF/LF，所以一律单行 contains，不写跨行断言
      // （跨行断言在 CRLF 下会假绿）。
      expect(controller, contains('bool get _ohosBackgroundTimerFrozen =>'));
      expect(
        controller,
        contains('Utils.isOhos && isBackground && !recording.active;'),
      );
    });
  });

  group('service keeps the self-heal off the serial queue', () {
    test('verify/start are awaited outside the queue body', () {
      // 队列体内 await 一个同样要排队的操作 = 等自己完成 = 直接锁死。
      final service = File(servicePath).readAsStringSync();
      final update = _bodyOf(service, 'Future<void> updatePlaybackState(');
      expect(update, contains('_maintainOhosTask(playing)'));
      final maintain = _bodyOf(service, 'Future<void> _maintainOhosTask(');
      expect(maintain, isNot(contains('_enqueue(')));
    });
  });
}

/// 取某个函数/方法/getter 的函数体文本。
///
/// 仓库是 mixed EOL，所以匹配签名用单行 contains、抽体用括号/花括号配平而不是
/// 跨行正则 —— 跨行正则在 CRLF/LF 混排下会静默匹配不到，测试会假绿。
///
/// 必须先跳过参数列表：`updatePlaybackState({required bool playing, …})` 这种
/// 命名参数的 `{` 出现在参数表里，直接找第一个 `{` 会抽到参数表而不是函数体。
String _bodyOf(String source, String signature) {
  final int start = source.indexOf(signature);
  if (start < 0) {
    fail('signature not found: $signature');
  }
  int cursor = start;
  final int paren = source.indexOf('(', start);
  final int firstBrace = source.indexOf('{', start);
  if (paren >= 0 && (firstBrace < 0 || paren < firstBrace)) {
    var depth = 0;
    for (var i = paren; i < source.length; i++) {
      final String ch = source[i];
      if (ch == '(') {
        depth += 1;
      } else if (ch == ')') {
        depth -= 1;
        if (depth == 0) {
          cursor = i;
          break;
        }
      }
    }
  }
  final int open = source.indexOf('{', cursor);
  if (open < 0) {
    fail('body not found for: $signature');
  }
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    final String ch = source[i];
    if (ch == '{') {
      depth += 1;
    } else if (ch == '}') {
      depth -= 1;
      if (depth == 0) {
        return source.substring(open, i + 1);
      }
    }
  }
  fail('unbalanced body for: $signature');
}
