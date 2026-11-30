import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/background_playback_service.dart';

/// 鸿蒙「实况窗」这条路的官方结论（写在这里避免下一个人重新查一遍）：
/// 华为只让 AVSession Kit 与 Call Service Kit 自动接入实况窗，
/// Live View Kit 的 16 个 event 里没有任何音视频/直播场景，
/// 且「直播订阅」被明文写进不适用清单，未申请权益会直接 1003500005。
/// 所以本项目不写 Live View Kit，只把 AVSession 的元数据/状态喂全，
/// 卡片 UI 与展开动画全部交给系统绘制。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('simple_live/background_playback_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('AVSession bridge registers the controls the live panel renders', () {
    final plugin = File(
      'ohos/entry/src/main/ets/plugins/OhosBackgroundPlaybackPlugin.ets',
    ).readAsStringSync();

    // 会话类型必须与长时任务场景 `audioPlayback` 对齐，所以用 audio；
    // video 会话是"前台看视频"的语义，拿不到实况窗，还会被后台管控掐掉音频。
    expect(
      plugin,
      contains(
          "createAVSession(this.context, 'simple_live_playback', 'audio')"),
    );
    expect(plugin, contains('metadata.subtitle'));
    expect(plugin, contains('next.duration = durationMs'));
    // 进度条靠 position.elapsedTime + updateTime，系统自己按 speed 推算。
    expect(plugin, contains('elapsedTime'));
    expect(plugin, contains('updateTime'));
    // 官方规范：直播没有时长，所以不注册进度控制；±15 只在拿到 duration 之后
    // 才动态注册，回到直播再注销。所以 `ensureSession` 里只能有 play/pause。
    expect(plugin, contains("session.on('play'"));
    expect(plugin, contains("session.on('pause'"));
    // 直播没有时长，所以连 seek 都不注册（官方《基础播控》）。
    const seekHandler = "session.on('seek'";
    expect(plugin, isNot(contains(seekHandler)));
    expect(
        plugin, contains('await this.syncProgressCommands(durationMs > 0);'));
    expect(plugin, contains("session.off('rewind')"));
    expect(plugin, contains("session.off('fastForward')"));
    expect(plugin, contains('progressCommandsRegistered'));
  });

  test('session failures never take the background task down with them', () {
    final plugin = File(
      'ohos/entry/src/main/ets/plugins/OhosBackgroundPlaybackPlugin.ets',
    ).readAsStringSync();

    // 会话注册失败会让整条退后台音频消失：ensureSession 里任何一步异常都会
    // 冒泡到 start 的 catch，startBackgroundRunning 就永不执行。现在会话侧
    // 全部降级成 console.warn，长时任务单独一个 try。
    expect(
      plugin,
      contains('console.warn(`AVSession unavailable, background task only:'),
    );
    final sessionGuard = plugin.indexOf(
      'console.warn(`AVSession unavailable, background task only:',
    );
    final backgroundStart = plugin.indexOf(
      'await backgroundTaskManager.startBackgroundRunning(',
    );
    expect(sessionGuard, greaterThan(0));
    expect(backgroundStart, greaterThan(sessionGuard));
    // 会话内部：元数据/状态失败也不能拆会话，只有 activate 失败才算不可用。
    expect(plugin, contains('console.warn(`setAVMetadata failed:'));
    expect(plugin, contains('console.warn(`setAVPlaybackState failed:'));
    // 元数据带封面失败时去掉封面重试，保证标题一定上屏。
    expect(
      plugin,
      contains('setAVMetadata with artwork failed, retrying without it:'),
    );
  });

  test('playback state is pushed only when it actually changed', () {
    final plugin = File(
      'ohos/entry/src/main/ets/plugins/OhosBackgroundPlaybackPlugin.ets',
    ).readAsStringSync();

    // 官方《基础播控》：不需要实时设置进度，状态/进度/倍速变化时才更新。
    expect(plugin, contains('lastPushedStateSignature'));
    expect(
      plugin,
      contains('if (signature === this.lastPushedStateSignature) {'),
    );
    // 三个会改状态的地方（setPlaybackState / start / stop）全部走去重后的推送，
    // 不再有任何一处裸调 setAVPlaybackState(this.playbackState)。
    expect(plugin, contains('await this.pushPlaybackState();'));
    const rawStatePush = 'this.session?.setAVPlaybackState(this.playbackState';
    expect(plugin, isNot(contains(rawStatePush)));
    // 下发失败要清签名，否则同状态再也没机会重试。
    final int pushStart =
        plugin.indexOf('private async pushPlaybackState(): Promise<void> {');
    expect(pushStart, greaterThan(0));
    expect(
      plugin.substring(pushStart),
      contains("this.lastPushedStateSignature = '';"),
    );
  });

  test('background play mode is only declared when the user opts out', () {
    final plugin = File(
      'ohos/entry/src/main/ets/plugins/OhosBackgroundPlaybackPlugin.ets',
    ).readAsStringSync();

    // audio 会话的默认值本来就是 ENABLE_BACKGROUND_PLAY；实测 video 会话
    // 显式改 ENABLE 会让系统在退后台时掐掉音频。因此开启方向
    // 保持不下发，只有用户关掉应用内「后台播放」时才显式 DISABLE。
    expect(plugin, contains('backgroundPlayModeApplied'));
    expect(
      plugin,
      contains(
          'if (this.backgroundPlayEnabled && !this.backgroundPlayModeApplied) {'),
    );
    expect(
      plugin,
      contains('avSession.BackgroundPlayMode.DISABLE_BACKGROUND_PLAY'),
    );
    expect(
      plugin,
      contains('avSession.BackgroundPlayMode.ENABLE_BACKGROUND_PLAY'),
    );
  });

  test('OHOS playback state carries the panel geometry', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final service = BackgroundPlaybackService.test(
      channel: channel,
      supported: true,
      ohos: true,
    );

    await service.updatePlaybackState(
      playing: true,
      position: const Duration(seconds: 12),
      duration: const Duration(minutes: 13, seconds: 44),
      buffered: const Duration(seconds: 40),
    );

    // 播放中的首次上报现在还会带一次保活核对（verifyTask），
    // 所以这里只挑自己那条，不用 calls.single。
    final stateCall =
        calls.singleWhere((MethodCall c) => c.method == 'setPlaybackState');
    expect(stateCall.method, 'setPlaybackState');
    expect(stateCall.arguments, {
      'playing': true,
      'positionMs': 12000,
      'durationMs': 824000,
      'bufferedMs': 40000,
    });
  });

  test('Android payload stays untouched by the panel fields', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final service = BackgroundPlaybackService.test(
      channel: channel,
      supported: true,
      ohos: false,
    );

    await service.updatePlaybackState(
      playing: true,
      position: const Duration(seconds: 12),
      duration: const Duration(minutes: 13, seconds: 44),
      buffered: const Duration(seconds: 40),
    );
    await service.setBackgroundPlayEnabled(true);

    // 同一条 channel 两平台共用：Android 只认 playing，多带的键一律不发。
    expect(calls.single.method, 'setPlaybackState');
    expect(calls.single.arguments, {'playing': true});
    expect(calls.length, 1);
  });

  test('background play mode is announced on OHOS before start/stop', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final service = BackgroundPlaybackService.test(
      channel: channel,
      supported: true,
      ohos: true,
    );

    await service.setBackgroundPlayEnabled(true);
    await service.setBackgroundPlayEnabled(false);

    expect(calls.map((call) => call.method), [
      'setBackgroundPlayEnabled',
      'setBackgroundPlayEnabled',
    ]);
    expect(calls.map((call) => call.arguments), [
      {'enabled': true},
      {'enabled': false},
    ]);
  });

  test('seek commands from the panel are guarded in source', () {
    final source = File(
      'lib/services/background_playback_service.dart',
    ).readAsStringSync();

    // 直播流 duration 为 0，所以任何位移类命令一律忽略，否则 AVPlayer 会卡死。
    expect(source, contains('if (duration <= Duration.zero) return;'));
    // 建议步长的单位官方不统一（API 参考写毫秒、skipIntervals 是秒），所以先归一再夹逼。
    expect(source, contains('final stepMs = raw >= 1000 ? raw : raw * 1000;'));
    expect(source, contains('const capMs = 10 * 60 * 1000;'));
  });

  test('live panel sync is change-driven, not time-driven', () {
    final player = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();

    expect(player, contains('_syncOhosLivePanel('));
    expect(player, contains('DateTime? _lastOhosLivePanelSyncAt;'));
    // 每秒推一次会被系统判为后台负载过高，所以只在推算位置与实际位置
    // 偏差超阈值（= 用户 seek / 换线路）或超保活间隔时才推。
    expect(player, contains('static const Duration _ohosPanelJumpTolerance'));
    expect(player, contains('static const Duration _ohosPanelKeepAlive'));
    expect(player, contains('final jumped = drift > _ohosPanelJumpTolerance;'));
    expect(
        player, contains('final keepAlive = elapsed > _ohosPanelKeepAlive;'));
    expect(
      player,
      isNot(contains(
          'now.difference(_lastOhosLivePanelSyncAt!) < const Duration(seconds: 1)')),
    );
    // 状态翻转必须抢在判定之前同步后台播放，否则后台保命符会晚一拍。
    final int syncStart = player.indexOf('Future<void> _syncOhosLivePanel(');
    expect(syncStart, greaterThan(0));
    expect(
      player.indexOf('if (playingChanged) {', syncStart),
      lessThan(
          player.indexOf('final expected = _lastOhosPanelPosition', syncStart)),
    );
    // fork 的 buffered 是 List<DurationRange>，播控中心要的是时间点。
    expect(player, contains('buffered.last.end'));
    // 后台播放模式必须先与应用内开关对齐，再决定 start/stop。
    expect(
      player,
      contains('setBackgroundPlayEnabled(allowed)'),
    );
  });
}
