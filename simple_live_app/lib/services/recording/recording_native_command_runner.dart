import 'package:flutter/services.dart';

/// Serializes native recording mutations before they cross the platform
/// channel. The native side has the final FIFO, while this queue prevents
/// Dart callers from racing start, stop, and release requests.
abstract interface class RecordingNativeCommandRunner {
  Future<void> initialize({required int generation});

  Future<void> start({required int generation, required String path});

  Future<void> stop({required int generation});

  Future<void> release({required int generation});

  Future<Map<String, dynamic>> poll({required int generation});

  Future<Map<String, dynamic>> capabilities();
}

class MethodChannelRecordingNativeCommandRunner
    implements RecordingNativeCommandRunner {
  MethodChannelRecordingNativeCommandRunner({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('simple_live/ohos_mpv');

  final MethodChannel _channel;
  Future<void> _tail = Future<void>.value();

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final next = _tail.then((_) => operation());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  @override
  Future<void> initialize({required int generation}) => _enqueue(() async {
        await _channel.invokeMethod<void>('recordingInit', {
          'generation': generation,
        });
      });

  @override
  Future<void> start({required int generation, required String path}) =>
      _enqueue(() async {
        await _channel.invokeMethod<void>('recordingStartJob', {
          'path': path,
          'generation': generation,
        });
      });

  @override
  Future<void> stop({required int generation}) => _enqueue(() async {
        await _channel.invokeMethod<void>('recordingCancelJob', {
          'generation': generation,
        });
      });

  @override
  Future<void> release({required int generation}) => _enqueue(() async {
        await _channel.invokeMethod<void>('recordingReleaseJob', {
          'generation': generation,
        });
      });

  @override
  Future<Map<String, dynamic>> poll({required int generation}) =>
      _enqueue(() async {
        final value = await _channel.invokeMethod<Object?>('recordingPollJob', {
          'generation': generation,
        });
        return _map(value);
      });

  @override
  Future<Map<String, dynamic>> capabilities() => _enqueue(() async {
        final value = await _channel
            .invokeMethod<Object?>('getRecordingCapabilities');
        return _map(value);
      });

  static Map<String, dynamic> _map(Object? value) {
    if (value is Map) {
      return value.map((key, value) => MapEntry('$key', value));
    }
    return const <String, dynamic>{};
  }
}

class OhosMpvRecordingException implements Exception {
  const OhosMpvRecordingException(this.code, this.message);

  factory OhosMpvRecordingException.from(Object error) {
    if (error is PlatformException) {
      return OhosMpvRecordingException(error.code, error.message ?? '$error');
    }
    return OhosMpvRecordingException('native_recording_failed', '$error');
  }

  final String code;
  final String message;

  @override
  String toString() => 'OhosMpvRecordingException($code): $message';
}
