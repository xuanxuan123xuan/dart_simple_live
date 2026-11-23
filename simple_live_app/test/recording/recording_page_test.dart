import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/recordings/recording_session_tile.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';

void main() {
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
