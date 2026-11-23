/// Transport used by the recording source to talk to a native MPV client.
///
/// The OHOS implementation is supplied by the player integration. Keeping
/// this contract in the Dart layer lets recording management and tests run
/// without loading libmpv or depending on platform plugin internals.
abstract interface class RecordingMpvBridge {
  Future<void> command(List<String> command);

  Future<String> getProperty(String name);

  /// Waits for all requests sent through this bridge to settle.
  Future<void> drain();

  /// Closes the owned client after [drain] has completed.
  Future<void> close();
}

class RecordingNativeResult {
  const RecordingNativeResult({required this.success, this.output = ''});

  final bool success;
  final String output;
}

abstract interface class RecordingNativeCommand {
  Future<void> cancel();
}

/// Abstract seam for a future native MPV/command implementation. The OHOS
/// recording manager can be tested without loading a native library.
abstract interface class RecordingNativeCommandRunner {
  Future<RecordingNativeCommand> runFfmpeg(
    List<String> arguments,
    void Function(RecordingNativeResult result) onComplete,
  );

  Future<RecordingNativeCommand> runFfprobe(
    List<String> arguments,
    void Function(RecordingNativeResult result) onComplete,
  );
}

class UnsupportedRecordingNativeCommand implements RecordingNativeCommand {
  const UnsupportedRecordingNativeCommand();

  @override
  Future<void> cancel() async {}
}

class UnsupportedRecordingNativeCommandRunner
    implements RecordingNativeCommandRunner {
  const UnsupportedRecordingNativeCommandRunner();

  @override
  Future<RecordingNativeCommand> runFfmpeg(
    List<String> arguments,
    void Function(RecordingNativeResult result) onComplete,
  ) async {
    onComplete(const RecordingNativeResult(success: false));
    return const UnsupportedRecordingNativeCommand();
  }

  @override
  Future<RecordingNativeCommand> runFfprobe(
    List<String> arguments,
    void Function(RecordingNativeResult result) onComplete,
  ) => runFfmpeg(arguments, onComplete);
}

/// Bridge used when a player does not expose a native recording client.
class UnsupportedRecordingMpvBridge implements RecordingMpvBridge {
  const UnsupportedRecordingMpvBridge();

  @override
  Future<void> command(List<String> command) =>
      Future<void>.error(UnsupportedError('OHOS MPV bridge unavailable'));

  @override
  Future<String> getProperty(String name) =>
      Future<String>.error(UnsupportedError('OHOS MPV bridge unavailable'));

  @override
  Future<void> drain() async {}

  @override
  Future<void> close() async {}
}
