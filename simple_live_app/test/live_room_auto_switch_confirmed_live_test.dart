import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  group('findNextConfirmedLiveRoom', () {
    test('skips offline and unknown candidates and lands on a live one', () async {
      final statuses = <String, LiveStatusState>{
        'a': LiveStatusState.live,
        'b': LiveStatusState.offline,
        'c': LiveStatusState.unknown,
        'd': LiveStatusState.live,
      };
      final checked = <String>[];

      final target = await findNextConfirmedLiveRoom<String>(
        rooms: const ['a', 'b', 'c', 'd'],
        isCurrent: (room) => room == 'a',
        checkStatus: (room) async {
          checked.add(room);
          return statuses[room]!;
        },
      );

      expect(target, 'd');
      expect(checked, ['b', 'c', 'd']);
    });

    test('never returns the current room even when it wraps around', () async {
      var checks = 0;
      final target = await findNextConfirmedLiveRoom<String>(
        rooms: const ['a', 'b'],
        isCurrent: (room) => room == 'b',
        checkStatus: (room) async {
          checks++;
          return LiveStatusState.live;
        },
      );

      expect(target, 'a');
      expect(checks, 1);
    });

    test('gives up after maxChecks candidates', () async {
      var checks = 0;
      final target = await findNextConfirmedLiveRoom<String>(
        rooms: const ['a', 'b', 'c', 'd'],
        isCurrent: (room) => room == 'a',
        checkStatus: (room) async {
          checks++;
          return LiveStatusState.offline;
        },
        maxChecks: 2,
      );

      expect(target, isNull);
      expect(checks, 2);
    });

    test('a failing status check does not block later candidates', () async {
      final target = await findNextConfirmedLiveRoom<String>(
        rooms: const ['a', 'b', 'c'],
        isCurrent: (room) => room == 'a',
        checkStatus: (room) async {
          if (room == 'b') throw StateError('network');
          return LiveStatusState.live;
        },
      );

      expect(target, 'c');
    });

    test('stops when the room generation moved on mid-check', () async {
      var current = true;
      final target = await findNextConfirmedLiveRoom<String>(
        rooms: const ['a', 'b', 'c'],
        isCurrent: (room) => room == 'a',
        checkStatus: (room) async {
          current = false;
          return LiveStatusState.live;
        },
        shouldContinue: () => current,
      );

      expect(target, isNull);
    });

    test('returns null for an empty list', () async {
      final target = await findNextConfirmedLiveRoom<String>(
        rooms: const [],
        isCurrent: (_) => false,
        checkStatus: (_) async => LiveStatusState.live,
      );

      expect(target, isNull);
    });
  });
}