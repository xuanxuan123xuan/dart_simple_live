import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/player/mpv_ohos_controller.dart';

/// Keeps the session's file lease until native playback has actually closed,
/// including the route's reverse transition and asynchronous widget disposal.
class RecordingPlaybackLifetime {
  Future<void> Function()? _close;
  bool _closing = false;
  Future<void> close() async {
    _closing = true;
    await _close?.call();
  }
}

class RecordingPlayerPage extends StatefulWidget {
  const RecordingPlayerPage({
    required this.path,
    required this.title,
    this.lifetime,
    super.key,
  });

  final String path;
  final String title;
  final RecordingPlaybackLifetime? lifetime;
  static final Set<Future<void> Function()> _closers = {};

  /// Keep the engine alive while local playback releases native video output.
  static Future<void> closeAll() async {
    await Future.wait(_closers.toList().map((close) => close()));
  }

  @override
  State<RecordingPlayerPage> createState() => _RecordingPlayerPageState();
}

class _RecordingPlayerPageState extends State<RecordingPlayerPage> {
  Player? _player;
  VideoController? _videoController;
  MpvOhosVideoController? _localPlayer;
  Timer? _firstFrameTimeout;
  Duration? _duration;
  double? _seekPosition;
  String? _error;
  bool _closing = false;
  Future<void>? _opening;
  Future<void>? _closePending;
  StreamSubscription<String>? _errors;

  @override
  void initState() {
    super.initState();
    widget.lifetime?._close = _closePlayer;
    if (widget.lifetime?._closing ?? false) {
      _closing = true;
      _error = '回放已关闭';
      return;
    }
    if (Utils.isOhos) {
      final player = MpvOhosVideoController.recordingFile(widget.path);
      _localPlayer = player;
      player.addListener(_localValueChanged);
      player.onFatal = _showError;
      RecordingPlayerPage._closers.add(_closePlayer);
      _opening = _openLocal(player);
      return;
    }
    try {
      final player =
          Player(configuration: PlayerConfiguration(title: widget.title));
      _player = player;
      RecordingPlayerPage._closers.add(_closePlayer);
      _videoController = VideoController(player);
      _errors = player.stream.error.listen((error) {
        if (mounted && !_closing) setState(() => _error = '播放录制文件失败：$error');
      });
      _opening = _open(player);
    } catch (error) {
      _error = '创建回放播放器失败：$error';
    }
  }

  Future<void> _openLocal(MpvOhosVideoController player) async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (_closing) return;
      await player.mpvCreate();
      if (_closing) return;
      await player.mpvLoad(url: Uri.file(widget.path).toString());
      if (_closing) return;
      await player.waitForFileLoaded(const Duration(seconds: 12));
      if (_closing) return;
      _duration = parseMpvOhosDurationSeconds(
        await player.readProperty('duration') ?? '',
      );
      if (!player.visualReady && !_closing) {
        _firstFrameTimeout = Timer(const Duration(seconds: 10), () {
          _showError('录制文件未能解码出画');
        });
      }
      _localValueChanged();
    } on PlatformException catch (error) {
      _showError(error.message ?? '无法打开录制文件');
    } on Object {
      _showError('无法打开录制文件');
    }
  }

  void _localValueChanged() {
    if (_localPlayer?.visualReady ?? false) _firstFrameTimeout?.cancel();
    if (mounted && !_closing) setState(() {});
  }

  void _showError(String message) {
    if (mounted && !_closing) setState(() => _error = message);
  }

  Future<void> _localControl(Future<void> Function() action) async {
    try {
      await action();
    } on Object {
      _showError('无法控制录制回放');
    }
  }

  Future<void> _open(Player player) async {
    try {
      await player.open(Media(widget.path));
    } catch (error) {
      if (mounted && !_closing) setState(() => _error = '打开录制文件失败：$error');
    }
  }

  Future<void> _closePlayer() {
    return _closePending ??= _finishClose().then<void>((_) {},
        onError: (Object error, StackTrace stack) {
      _closePending = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _finishClose() async {
    _closing = true;
    await _errors?.cancel();
    _firstFrameTimeout?.cancel();
    await _opening;
    final localPlayer = _localPlayer;
    if (localPlayer != null) {
      localPlayer.removeListener(_localValueChanged);
      await localPlayer.dispose();
      _localPlayer = null;
    }
    await _player?.dispose();
    RecordingPlayerPage._closers.remove(_closePlayer);
    widget.lifetime?._close = null;
  }

  @override
  void dispose() {
    unawaited(_closePlayer().catchError((Object error) {
      debugPrint('关闭录制回放播放器失败：$error');
    }));
    super.dispose();
  }

  Widget _localPlayback(MpvOhosVideoController player) {
    if (!player.visualReady) return const CircularProgressIndicator();

    final surface = player.surfaceSize;
    final position = player.value.position.inMilliseconds;
    final duration = _duration?.inMilliseconds ?? 0;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: surface.width,
                height: surface.height,
                child: Texture(textureId: player.textureId),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Row(
            children: [
              IconButton(
                tooltip: player.value.isPlaying ? '暂停' : '播放',
                color: Colors.white,
                icon: Icon(player.value.isPlaying ? Icons.pause : Icons.play_arrow),
                onPressed: () => _localControl(() async {
                  if (player.value.isPlaying) {
                    await player.pause();
                  } else {
                    if (player.eofReached) await player.seekTo(Duration.zero);
                    await player.play();
                  }
                }),
              ),
              if (duration > 0)
                Expanded(
                  child: Slider(
                    value: _seekPosition ?? position.clamp(0, duration).toDouble(),
                    max: duration.toDouble(),
                    onChanged: (value) => setState(() => _seekPosition = value),
                    onChangeEnd: (value) async {
                      await _localControl(
                        () => player.seekTo(Duration(milliseconds: value.round())),
                      );
                      if (mounted && !_closing) setState(() => _seekPosition = null);
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final videoController = _videoController;
    final localPlayer = _localPlayer;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
              )
            : localPlayer != null
                ? _localPlayback(localPlayer)
                : videoController == null
                    ? const CircularProgressIndicator()
                    : Video(controller: videoController),
      ),
    );
  }
}
