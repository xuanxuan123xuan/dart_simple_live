import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:simple_live_app/modules/live_room/player/mpv_ohos_controller.dart';
import 'package:simple_live_app/services/mpv_options_service.dart';

abstract interface class MultiRoomBackend {
  Duration get position;
  bool get playing;
  bool get buffering;
  String? get source;
  Stream<Duration> get positions;
  Future<void> open(String url, Map<String, String>? headers,
      {required bool play});
  Future<void> setVolume(double percent);
  Future<void> pause();
  Future<void> play();
  Future<void> stop();
  Future<void> dispose();
  Future<String?> property(String name);
  Future<void> writeSpeed(double speed);
  Widget video({Key? key, required bool preview});
}

class MediaKitBackend implements MultiRoomBackend {
  MediaKitBackend(this.media);
  final Player media;
  late final videoController = VideoController(media,
      configuration: MpvOptionsService.videoControllerConfiguration());

  @override
  String? get source {
    final playlist = media.state.playlist;
    if (playlist.index < 0 || playlist.index >= playlist.medias.length) {
      return null;
    }
    return playlist.medias[playlist.index].uri;
  }

  @override
  Duration get position => media.state.position;
  @override
  bool get playing => media.state.playing;
  @override
  bool get buffering => media.state.buffering;
  @override
  Stream<Duration> get positions => media.stream.position;
  @override
  Future<void> open(String url, Map<String, String>? headers,
          {required bool play}) =>
      media.open(Media(url, httpHeaders: headers), play: play);
  @override
  Future<void> setVolume(double percent) => media.setVolume(percent);
  @override
  Future<void> pause() => media.pause();
  @override
  Future<void> play() => media.play();
  @override
  Future<void> stop() => media.stop();
  @override
  Future<void> dispose() => media.dispose();
  @override
  Future<String?> property(String name) async {
    final platform = media.platform;
    if (platform is! NativePlayer) return null;
    try {
      final dynamic native = platform;
      return (await native.getProperty(name))?.toString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSpeed(double speed) async {
    final platform = media.platform;
    if (platform is NativePlayer) {
      final dynamic native = platform;
      await native.setProperty('speed', speed.toStringAsFixed(3));
    }
  }

  @override
  Widget video({Key? key, required bool preview}) {
    if (!preview) {
      return Video(
          key: key,
          controller: videoController,
          controls: NoVideoControls,
          fit: BoxFit.contain);
    }
    return Video(
      key: key,
      controller: videoController,
      controls: NoVideoControls,
      fit: BoxFit.contain,
      wakelock: false,
      pauseUponEnteringBackgroundMode: true,
      resumeUponEnteringForegroundMode: false,
    );
  }
}

class OhosMpvBackend implements MultiRoomBackend {
  OhosMpvBackend(
      {required this.preview,
      required this.onBuffering,
      required this.onFailure,
      required this.cancelled});
  final bool preview;
  final ValueChanged<bool> onBuffering;
  final ValueChanged<String> onFailure;
  final bool Function() cancelled;
  final _positions = StreamController<Duration>.broadcast();
  final _output = ValueNotifier<(int, Size)?>(null);
  MpvOhosVideoController? _active;
  Timer? _startup;
  bool _closed = false;

  @override
  Duration get position => _active?.value.position ?? Duration.zero;
  @override
  bool get playing => _active?.value.isPlaying ?? false;
  @override
  bool get buffering => _active?.value.isBuffering ?? false;
  @override
  String? get source => _active?.dataSource;
  @override
  Stream<Duration> get positions => _positions.stream;
  @override
  Future<String?> property(String name) async => _active?.readProperty(name);
  @override
  Future<void> writeSpeed(double speed) async =>
      _active?.setPlaybackSpeed(speed);
  @override
  Future<void> setVolume(double percent) async =>
      _active?.setVolume(percent / 100);
  @override
  Future<void> pause() async {
    _startup?.cancel();
    await _active?.pause();
  }

  @override
  Future<void> play() async {
    final controller = _active;
    if (controller == null) return;
    await controller.play();
    if (controller.visualReady ||
        !identical(controller, _active) ||
        _startup?.isActive == true) return;
    _startup = Timer(Duration(seconds: preview ? 10 : 18), () {
      if (!controller.visualReady && identical(controller, _active)) {
        controller.onFatal?.call('直播画面加载超时');
      }
    });
  }

  @override
  Future<void> open(String url, Map<String, String>? headers,
      {required bool play}) async {
    await stop();
    if (_closed || cancelled()) return;
    final controller = MpvOhosVideoController(
      url: url,
      httpHeaders: headers ?? const {},
      role: preview ? MpvOhosRole.preview : MpvOhosRole.tile,
      initialVolume: 0,
    );
    _active = controller;
    bool current() =>
        identical(controller, _active) && !_closed && !cancelled();
    var failed = false;
    bool? lastBuffering;
    void fail(String message) {
      if (!current() || failed) return;
      failed = true;
      _startup?.cancel();
      onFailure(message);
    }

    controller.onFatal = fail;
    controller.onHeartbeat = (_, position) {
      if (current() && controller.visualReady) _positions.add(position);
    };
    controller.addListener(() {
      if (!current()) return;
      if (lastBuffering != buffering) {
        lastBuffering = buffering;
        onBuffering(buffering);
      }
      if (controller.visualReady) {
        _startup?.cancel();
        _output.value = (controller.textureId, controller.surfaceSize);
      }
      if (controller.eofReached) fail('直播流已结束');
    });
    try {
      await controller.mpvCreate().timeout(const Duration(seconds: 8));
      if (!current()) return;
      await controller.applyPlaybackProfile(lowLatency: false);
      await controller.applyUserOverrides();
      if (!current()) return;
      await controller.mpvLoad(url: url, headers: headers ?? const {});
      if (!current()) return;
      if (play) {
        await this.play();
      } else {
        await controller.pause();
      }
    } catch (_) {
      await stop();
      rethrow;
    } finally {
      if (!current() && identical(_active, controller)) await stop();
    }
  }

  @override
  Future<void> stop() async {
    final old = _active;
    _active = null;
    _startup?.cancel();
    if (!_closed) _output.value = null;
    await old?.dispose();
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    await stop();
    _closed = true;
    _output.dispose();
    await _positions.close();
  }

  @override
  Widget video({Key? key, required bool preview}) =>
      ValueListenableBuilder<(int, Size)?>(
        key: key,
        valueListenable: _output,
        builder: (_, output, __) {
          if (output == null) return const SizedBox.expand();
          return FittedBox(
              fit: BoxFit.contain,
              child: SizedBox.fromSize(
                size: output.$2,
                child: Texture(textureId: output.$1),
              ));
        },
      );
}

/// Platform quality lists are ordered from best to lowest. When labels do
/// not identify a resolution, use the lowest rendition for secondary video.
int ohosInitialQuality(List<String> labels,
    {required bool preview, required int rooms}) {
  final limit = preview
      ? 480
      : rooms > 2
          ? 540
          : 720;
  final resolution = RegExp(
      r'(?<!\d)(2160|1440|1080|900|720|600|576|540|480|450|360|320|270|240|180)\s*[pP](?![a-zA-Z])');
  for (var i = 0; i < labels.length; i++) {
    final label = labels[i];
    final match = resolution.firstMatch(label);
    final height = match != null
        ? int.parse(match[1]!)
        : label.contains('标清')
            ? 480
            : label == '高清'
                ? 720
                : null;
    if (height != null && height <= limit) return i;
  }
  return labels.length - 1;
}
