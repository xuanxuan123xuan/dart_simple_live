import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/live_room_recording_coordinator.dart';
import 'package:simple_live_app/services/recording/recording_models.dart';
import 'package:simple_live_app/services/recording/recording_service.dart';

class _Source extends Fake implements RecordingSource {}

class _Service extends ChangeNotifier implements RecordingService {
  @override
  RecordingSession? activeSession;
  @override
  bool get isRecording => activeSession != null;
  RecordingSource? source;
  @override
  bool ownsSource(RecordingSource value) => identical(value, source);

  bool fail = false;
  int starts = 0;
  int stops = 0;
  Completer<void>? saving;
  @override
  Future<void> start(RecordingStartRequest request) async {
    source = request.source;
    activeSession = RecordingSession(
      id: (++starts).toString(),
      directory: 'test',
      roomId: request.roomId,
      roomTitle: request.roomTitle,
      platform: request.platform,
      mode: request.mode,
      createdAt: DateTime.now(),
    );
    notifyListeners();
  }

  @override
  Future<void> stop({String reason = 'manual'}) async {
    stops++;
    await saving?.future;
    activeSession!.status =
        fail ? RecordingStatus.failed : RecordingStatus.complete;
    activeSession!.outputPath = fail ? null : 'segment.mkv';
    activeSession = null;
    source = null;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final scenario in [
    'frame first',
    'capability first',
    'disabled',
    'save failed',
    'cancel',
    'unsupported',
    'background',
    'other room',
    'timeout',
    'cancel during save',
    'close',
    'newer source',
  ]) {
    testWidgets('segment resume: $scenario', (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final service = _Service();
      var room = 'room';
      var allowed = true;
      var preparations = 0;
      final coordinator = LiveRoomRecordingCoordinator(
        roomId: () => room,
        platform: () => 'site',
        roomTitle: () => 'title',
        canRecord: () => allowed,
        service: service,
        prepareRecording: (_) async {
          preparations++;
          return RecordingMode.videoOnly;
        },
        sourceFactory: (_, __) => _Source(),
        showMessage: (_) {},
      );
      addTearDown(coordinator.close);
      expect(coordinator.continueOnSwitch, isFalse);
      if (scenario != 'disabled') coordinator.setContinueOnSwitch(true);
      await coordinator.toggle(context);
      expect(coordinator.active, isTrue);
      service.fail = scenario == 'save failed';
      if (scenario == 'cancel during save') service.saving = Completer<void>();
      final stop = coordinator.stopForSourceChange('切换线路');
      if (service.saving != null) {
        final cancel = coordinator.stop();
        service.saving!.complete();
        await cancel;
      }
      await stop;
      await coordinator.stopForSourceChange('重连直播线路');
      await coordinator.stopForSourceChange('更换直播源');
      expect(service.stops, 1);
      expect(
          coordinator.waitingToResume,
          !['disabled', 'save failed', 'cancel during save']
              .contains(scenario));
      coordinator.sourceAssigned(2);
      await coordinator.sourceReady(1, firstFrame: true, supported: true);
      expect(service.starts, 1);
      if (scenario == 'cancel') await coordinator.toggle(context);
      if (scenario == 'close') await coordinator.close();
      if (scenario == 'timeout') await tester.pump(const Duration(seconds: 31));
      if (scenario == 'unsupported')
        await coordinator.sourceReady(2, supported: false);
      if (scenario == 'background') allowed = false;
      if (scenario == 'other room') room = 'other';
      if (scenario == 'newer source') coordinator.sourceAssigned(3);
      final frameFirst = scenario == 'frame first';
      await coordinator.sourceReady(2,
          firstFrame: frameFirst, supported: frameFirst ? null : true);
      expect(service.starts, 1);
      await coordinator.sourceReady(2, firstFrame: true, supported: true);
      await coordinator.sourceReady(2, firstFrame: true, supported: true);
      if (scenario == 'newer source') {
        expect(service.starts, 1);
        await coordinator.sourceReady(3, firstFrame: true, supported: true);
      }
      expect(
          service.starts,
          ['frame first', 'capability first', 'newer source'].contains(scenario)
              ? 2
              : 1);
      expect(preparations, 1);
      expect(coordinator.waitingToResume, isFalse);
    });
  }
}
