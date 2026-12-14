import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/recordings/recording_session_tile.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';

void main() {
  testWidgets('OHOS keeps video actions on one row for old burn failures',
      (tester) async {
    final session = RecordingSession(
      id: 'session',
      directory: '/tmp/session',
      roomId: 'room',
      roomTitle: '超长直播间标题超长直播间标题超长直播间标题',
      platform: 'test',
      mode: RecordingMode.burnDanmaku,
      exportBurnDanmaku: true,
      outputPath: '/tmp/session/raw.mkv',
      durationMs: 65000,
      createdAt: DateTime.utc(2026),
      status: RecordingStatus.failed,
    );
    var deleted = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SizedBox(
              width: 280,
              child: RecordingSessionTile(
                session: session,
                videoOnly: true,
                onDelete: () => deleted = true,
                onExport: () {},
                onCancelExport: () {},
                onShare: () {},
                onSaveAs: () {},
                onPlay: () {},
                onCompose: () {},
                onShareMaterials: () {},
              ))),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('01:05'), findsOneWidget);
    expect(find.text('原视频已保留'), findsOneWidget);
    expect(find.textContaining('弹幕'), findsNothing);
    expect(find.text('重试导出'), findsNothing);
    final y = tester.getCenter(find.byTooltip('分享')).dy;
    expect(tester.getCenter(find.text('另存为')).dy, closeTo(y, 2));
    expect(tester.getCenter(find.byTooltip('删除录制')).dy, y);
    await tester.tap(find.byTooltip('删除录制'));
    expect(deleted, isTrue);
  });

  test('recordings page is registered in the application routes', () {
    final routePath = File('lib/routes/route_path.dart').readAsStringSync();
    final pages = File('lib/routes/app_pages.dart').readAsStringSync();

    expect(routePath, contains('kRecordings'));
    expect(pages, contains('RoutePath.kRecordings'));
    expect(pages, contains('RecordingsPage'));
  });

  testWidgets('recording tile exposes export action', (tester) async {
    final session = RecordingSession(
      id: 'session',
      directory: '/tmp/session',
      roomId: 'room',
      roomTitle: '测试直播',
      platform: 'test',
      mode: RecordingMode.videoOnly,
      createdAt: DateTime.utc(2026),
      status: RecordingStatus.ready,
    );
    var exported = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RecordingSessionTile(
          session: session,
          onDelete: () {},
          onExport: () => exported = true,
          onCancelExport: () {},
          onShare: () {},
          onSaveAs: () {},
          onPlay: () {},
          onCompose: () {},
          onShareMaterials: () {},
        ),
      ),
    ));
    expect(find.text('导出'), findsOneWidget);
    await tester.tap(find.text('导出'));
    expect(exported, isTrue);
  });
}
