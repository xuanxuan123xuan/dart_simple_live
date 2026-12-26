import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/recordings/recording_session_tile.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:simple_live_app/widgets/ios_controls.dart';

void main() {
  testWidgets('recording actions retain disabled and available states',
      (tester) async {
    final session = RecordingSession(
      id: 'test',
      directory: '/recordings/test',
      roomId: '1',
      roomTitle: 'room',
      platform: 'test',
      mode: RecordingMode.videoOnly,
      createdAt: DateTime(2026),
      status: RecordingStatus.exporting,
    );
    void action() {}
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: RecordingSessionTile(
      session: session,
      operationBusy: true,
      onDelete: action,
      onExport: action,
      onCancelExport: action,
      onShare: action,
      onSaveAs: action,
      onPlay: action,
      onCompose: action,
      onShareMaterials: action,
    ))));
    final delete = tester.widget<IosGlassButton>(find.byType(IosGlassButton));
    expect(delete.action.onPressed, isNull);
    final bar = tester
        .widgetList<IosActionBar>(find.byType(IosActionBar))
        .singleWhere(
            (bar) => bar.actions.any((action) => action.label == '取消导出'));
    expect(bar.actions.single.label, '取消导出');
    expect(bar.actions.single.onPressed, isNull);
  });
}
