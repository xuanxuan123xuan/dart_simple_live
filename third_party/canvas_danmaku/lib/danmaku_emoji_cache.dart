import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Holds the first frame of each loaded emoji for the live and capture painters.
class DanmakuEmojiCache {
  DanmakuEmojiCache({
    required this.onChanged,
    ImageStream Function(String url)? resolve,
  }) : _resolve = resolve ?? _resolveImage;

  static const _maxImages = 128;
  static const _maxDimension = 128;
  static const _maxConcurrentLoads = 4;
  static const _maxQueuedUrls = 64;
  static const _failureCooldown = Duration(seconds: 30);

  final void Function() onChanged;
  final ImageStream Function(String url) _resolve;
  final _images = <String, ui.Image>{};
  final _queued = LinkedHashSet<String>();
  final _loading = <String, void Function()>{};
  final _failures = <String, Duration>{};
  final _clock = Stopwatch()..start();
  bool _drainScheduled = false;
  bool _disposed = false;

  late final Map<String, ui.Image> images = UnmodifiableMapView(_images);

  void precache(Iterable<String> urls) {
    if (_disposed) return;
    for (final url in urls) {
      // Refresh the recency of emoji used by newly admitted danmaku.
      final image = _images.remove(url);
      if (image != null) {
        _images[url] = image;
        continue;
      }
      if (_queued.length >= _maxQueuedUrls || _loading.containsKey(url)) {
        continue;
      }
      final failedAt = _failures[url];
      if (failedAt != null && _clock.elapsed - failedAt < _failureCooldown) {
        continue;
      }
      _queued.add(url);
    }
    _scheduleDrain();
  }

  void discardQueued() => _queued.clear();

  void _scheduleDrain() {
    if (_disposed ||
        _drainScheduled ||
        _queued.isEmpty ||
        _loading.length >= _maxConcurrentLoads) {
      return;
    }
    _drainScheduled = true;
    scheduleMicrotask(() {
      while (!_disposed &&
          _queued.isNotEmpty &&
          _loading.length < _maxConcurrentLoads) {
        final url = _queued.first;
        _queued.remove(url);
        _load(url);
      }
      _drainScheduled = false;
    });
  }

  void _load(String url) {
    try {
      final stream = _resolve(url);
      final listener = ImageStreamListener(
        (info, _) => _complete(url, info),
        onError: (_, __) => _complete(url, null),
      );
      // A cached image can call the listener synchronously from addListener.
      _loading[url] = () => stream.removeListener(listener);
      stream.addListener(listener);
    } catch (_) {
      _complete(url, null);
    }
  }

  void _complete(String url, ImageInfo? info) {
    final removeListener = _loading.remove(url);
    removeListener?.call();
    if (_disposed || (removeListener == null && info != null)) {
      info?.dispose();
      return;
    }
    if (info == null) {
      if (_failures.length == _maxImages && !_failures.containsKey(url)) {
        _failures.remove(_failures.keys.first);
      }
      _failures[url] = _clock.elapsed;
    } else {
      _failures.remove(url);
      if (_images.length == _maxImages) {
        _images.remove(_images.keys.first)!.dispose();
      }
      // The listener owns this handle. Pictures already recorded by either
      // painter retain their own reference to the underlying image.
      _images[url] = info.image;
      onChanged();
    }
    _scheduleDrain();
  }

  static ImageStream _resolveImage(String url) {
    const assetPrefix = 'asset://';
    final ImageProvider<Object> provider;
    if (url.startsWith(assetPrefix)) {
      provider = AssetImage(url.substring(assetPrefix.length));
    } else {
      provider = NetworkImage(url);
    }
    return ResizeImage(
      provider,
      width: _maxDimension,
      height: _maxDimension,
      policy: ResizeImagePolicy.fit,
    ).resolve(ImageConfiguration.empty);
  }

  void dispose() {
    _disposed = true;
    _clock.stop();
    discardQueued();
    for (final removeListener in _loading.values) {
      removeListener();
    }
    _loading.clear();
    _failures.clear();
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }
}
