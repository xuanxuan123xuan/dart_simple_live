import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/modules/other/debug_log_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_core/simple_live_core.dart' show CoreLog;

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    Log.setRecording(false);
    expect(Log.captureEnabled, !kReleaseMode);
    dir = await Directory.systemTemp.createTemp('runtime-log-');
    file = File('${dir.path}/current.log');
    Log.logFileWriter = LogFileWriter(sink: file.openWrite());
    CoreLog.enableLog = false;
    Log.setRecording(true);
  });

  tearDown(() async {
    await Log.disposeWriter();
    Log.debugLogs.clear();
    CoreLog.enableLog = true;
    await dir.delete(recursive: true);
  });

  test(
      'recording captures each diagnostic once and clearing keeps the file '
      '(release=$kReleaseMode)', () async {
    expect(CoreLog.enableLog, isTrue);
    Log.i('session started');
    Log.writeLog('player sample');
    expect(Log.debugLogs.map((e) => e.content),
        ['player sample', 'session started']);

    Log.debugLogs.clear();
    Log.setRecording(false);
    expect(CoreLog.enableLog, !kReleaseMode);
    expect(Log.logFileWriter, isNull);
    Log.writeLog('after closing');
    await Log.flushWriter();
    final text = await file.readAsString();
    expect(text, contains('session started'));
    expect(text, contains('player sample'));
    expect(text, isNot(contains('after closing')));
    expect(Log.debugLogs.isEmpty, kReleaseMode);
  });

  test('only the most recent runtime entries are kept', () {
    for (var i = 0; i <= Log.maxDebugLogs; i++) {
      Log.addDebugLog('line $i', null);
    }
    expect(Log.debugLogs, hasLength(Log.maxDebugLogs));
    expect(Log.debugLogs.first.content, 'line ${Log.maxDebugLogs}');
    expect(Log.debugLogs.last.content, 'line 1');
  });

  testWidgets('empty log page updates on a new entry and after clearing',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DebugLogPage()));
    expect(find.textContaining('暂无运行日志'), findsOneWidget);
    IconButton shareButton() =>
        tester.widget(find.widgetWithIcon(IconButton, Icons.share_outlined));
    expect(shareButton().onPressed, isNull);
    Log.addDebugLog('player sample', null);
    await tester.pump();
    expect(find.textContaining('player sample'), findsOneWidget);
    expect(shareButton().onPressed, isNotNull);
    await tester.tap(find.byTooltip('清空当前列表'));
    await tester.pump();
    expect(find.textContaining('暂无运行日志'), findsOneWidget);
    expect(shareButton().onPressed, isNull);
  });

  test('settings reads and writes redact login details', () async {
    final box = await Hive.openBox('runtime-settings', path: dir.path);
    addTearDown(box.close);
    final storage = LocalStorageService()..settingsBox = box;
    for (final key in [
      LocalStorageService.kBilibiliCookie,
      LocalStorageService.kDouyinCookie,
      LocalStorageService.kWebDAVUser,
      LocalStorageService.kWebDAVUri,
      LocalStorageService.kWebDAVPassword,
    ]) {
      await storage.setValue(key, 'private-value');
      expect(storage.getValue(key, ''), 'private-value');
    }
    expect(Log.debugLogs, isNotEmpty);
    expect(Log.debugLogs.map((e) => e.content),
        everyElement(contains('<redacted>')));
  });
}
