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

/// Bridge used when a player does not expose a native recording client.
class UnsupportedRecordingMpvBridge implements RecordingMpvBridge {
  const UnsupportedRecordingMpvBridge();

  @override
  Future<void> command(List<String> command) =>
      Future<void>.error(const UnsupportedError('OHOS MPV bridge unavailable'));

  @override
  Future<String> getProperty(String name) =>
      Future<String>.error(const UnsupportedError('OHOS MPV bridge unavailable'));

  @override
  Future<void> drain() async {}

  @override
  Future<void> close() async {}
}
