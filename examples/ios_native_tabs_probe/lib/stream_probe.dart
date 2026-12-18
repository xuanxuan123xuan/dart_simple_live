import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class StreamProbe extends StatefulWidget {
  const StreamProbe({
    super.key,
    required this.channel,
    required this.source,
    this.fixed = false,
  });
  final MethodChannel channel;
  final String source;
  final bool fixed;
  @override
  State<StreamProbe> createState() => _StreamProbeState();
}

class _StreamProbeState extends State<StreamProbe> with WidgetsBindingObserver {
  final player = Player();
  late final controller = VideoController(
    player,
    configuration: const VideoControllerConfiguration(
      enableHardwareAcceleration: false,
      hwdec: 'no',
    ),
  );
  late final Timer timer;
  final subscriptions = <StreamSubscription<dynamic>>[];
  final watch = Stopwatch()..start();
  bool ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    subscriptions.addAll([
      player.stream.error.listen((s) => log('error', s)),
      player.stream.buffering.listen((s) => log('buffer', s)),
      player.stream.playing.listen((s) => log('playing', s)),
      player.stream.completed.listen((s) => log('completed', s)),
    ]);
    controller.id.addListener(texture);
    timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      log('sample');
      if (!ready &&
          player.state.position.inMilliseconds >= 2000 &&
          controller.id.value != null) {
        setState(() => ready = true);
        log('ready');
      }
    });
    log('open');
    player
        .open(Media(widget.source))
        .catchError((Object e) => log('error', e.toString()));
  }

  void texture() => log('texture');
  void log(String kind, [Object? value]) {
    final s = player.state;
    unawaited(
      widget.channel.invokeMethod<void>('sample', {
        'at': DateTime.now().millisecondsSinceEpoch,
        'ms': watch.elapsedMilliseconds,
        'kind': kind,
        'value': value,
        'position': s.position.inMilliseconds,
        'playing': s.playing,
        'buffering': s.buffering,
        'tex': controller.id.value,
        'width': s.width,
        'height': s.height,
      }),
    );
  }

  @override
  void didChangeMetrics() => log('metrics');
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      log('lifecycle', state.name);
  @override
  void dispose() {
    log('dispose');
    timer.cancel();
    controller.id.removeListener(texture);
    WidgetsBinding.instance.removeObserver(this);
    for (final sub in subscriptions) {
      sub.cancel();
    }
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = Video(
      controller: controller,
      controls: NoVideoControls,
      pauseUponEnteringBackgroundMode: true,
      resumeUponEnteringForegroundMode: true,
    );
    final viewport = widget.fixed
        ? SizedBox(width: 640, height: 360, child: video)
        : AspectRatio(aspectRatio: 16 / 9, child: video);
    return Column(
      children: [
        Text(
          ready ? 'Video playing' : 'Starting stream',
          style: const TextStyle(color: Colors.white),
        ),
        Expanded(
          child: Center(
            child: viewport,
          ),
        ),
      ],
    );
  }
}
