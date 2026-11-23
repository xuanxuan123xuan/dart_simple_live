import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/recording/recording_diagnostics.dart';

void main() {
  test('diagnostics redact stream URLs and credentials', () async {
    final root = await Directory.systemTemp.createTemp('simple-live-log-');
    addTearDown(() => root.delete(recursive: true));
    final diagnostics = RecordingDiagnostics(
      supportDirectoryProvider: () async => root,
    );
    diagnostics.write(
      'recording.native.error',
      data: {'url': 'https://example.test/live?token=secret'},
      error: StateError('authorization: Bearer secret'),
    );
    await diagnostics.flush();
    final log = await File('${root.path}/log/recording.log').readAsString();
    expect(log, contains('<stream-url>'));
    expect(log, isNot(contains('secret')));
  });
}
