import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows fullscreen has a single native window-state owner', () {
    final controller = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();
    final runner = File(
      'windows/runner/flutter_window.cpp',
    ).readAsStringSync();

    expect(controller, isNot(contains('simple_live/windows_chrome')));
    expect(runner, isNot(contains('ApplyFullscreenChrome')));
    expect(runner, isNot(contains('RestoreWindowChrome')));
  });

  test('Windows fullscreen uses the app-owned method channel', () {
    final controller = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();
    final service = File(
      'lib/services/windows_fullscreen_service.dart',
    ).readAsStringSync();
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();
    final windowsBranchStart = controller.indexOf(
      'Future<bool> _setWindowsFullScreenState(bool value)',
    );
    final windowsBranch = controller.substring(windowsBranchStart);
    final nativeWindowsBranch = windowsBranch.substring(
      windowsBranch.indexOf('try {'),
      windowsBranch.indexOf('Future<void> _waitForWindowMaximizedState'),
    );

    expect(controller, contains('WindowsFullscreenService.setFullScreen'));
    expect(
      nativeWindowsBranch,
      isNot(contains('windowManager.setFullScreen(value)')),
    );
    expect(service, contains("simple_live/windows_fullscreen"));
    expect(runner, contains('windows_fullscreen_channel_'));
    expect(runner, contains('windows_fullscreen_.Enter(GetHandle())'));
    expect(runner, contains('windows_fullscreen_.Exit(GetHandle())'));
  });

  test('desktop fullscreen waits for the native request before completion', () {
    final source = File(
      'lib/modules/live_room/player/player_controller.dart',
    ).readAsStringSync();
    final enterStart = source.indexOf('Future<void> enterFullScreen()');
    final enterEnd = source.indexOf(
      'Future<void> restoreFullScreenSystemUi()',
      enterStart,
    );
    final enterFullScreen = source.substring(enterStart, enterEnd);
    final desktopStart = enterFullScreen.indexOf(
      "Log.d('Desktop fullscreen: enter start')",
    );
    final desktopEnter = enterFullScreen.substring(desktopStart);

    expect(desktopEnter, contains('_setWindowsFullScreenState(true)'));
    expect(desktopEnter, isNot(contains('_waitForWindowsFullScreenState(true)')));
    expect(desktopEnter, contains('fullScreenState.value = true'));
    expect(
      desktopEnter.indexOf('_setWindowsFullScreenState(true)'),
      lessThan(desktopEnter.indexOf('fullScreenState.value = true')),
    );
  });

  test('native fullscreen transition suppresses the old window frame', () {
    final fullscreen = File(
      'windows/runner/windows_fullscreen.cpp',
    ).readAsStringSync();
    final runner = File(
      'windows/runner/flutter_window.cpp',
    ).readAsStringSync();

    expect(fullscreen, contains('SWP_FRAMECHANGED'));
    expect(fullscreen, contains('SWP_NOOWNERZORDER'));
    expect(fullscreen, contains('SWP_NOACTIVATE'));
    expect(fullscreen, contains('SWP_NOCOPYBITS'));
    expect(fullscreen, contains('RedrawWindow'));
    expect(fullscreen, contains('DwmFlush'));
    expect(fullscreen, contains('DwmGetWindowAttribute'));
    expect(fullscreen, contains('DwmSetWindowAttribute'));
    expect(fullscreen, contains('kDwmTransitionsForcedDisabled'));
    expect(fullscreen, contains('SetWindowPlacement'));
    expect(runner, contains('WM_NCCALCSIZE'));
    expect(runner, contains('WM_NCPAINT'));
    expect(runner, contains('WM_NCACTIVATE'));
    expect(runner, contains('windows_fullscreen_.IsActive()'));
    expect(runner, contains('windows_fullscreen_.CompleteEnter(GetHandle())'));
  });

  test('fullscreen guards style changes and repaints only the client', () {
    final source = File(
      'windows/runner/windows_fullscreen.cpp',
    ).readAsStringSync();
    final enter = source.substring(
      source.indexOf('bool WindowsFullscreenController::Enter('),
      source.indexOf('bool WindowsFullscreenController::Exit('),
    );
    final guard = enter.indexOf('active_ = true');
    expect(guard, greaterThanOrEqualTo(0));
    expect(enter.indexOf('DisableDwmTransitions(window)'), greaterThan(guard));
    final changing = enter.indexOf('changing_style_ = true');
    final style = enter.indexOf('SetWindowStyle(');
    final ready = enter.indexOf('changing_style_ = false');
    expect(changing, greaterThan(guard));
    expect(style, greaterThan(changing));
    expect(ready, greaterThan(style));
    expect(enter.indexOf('SetWindowPos('), greaterThan(ready));
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();
    expect(runner, contains('windows_fullscreen_.IsChangingStyle()'));
    expect(runner, contains('params->rgrc[0] = params->rgrc[2]'));
    expect(enter, contains('WS_POPUP'));
    expect(enter, contains('WS_EX_WINDOWEDGE'));
    expect(enter, contains('SWP_NOREDRAW'));
    expect(enter, contains('RDW_ALLCHILDREN'));
    expect(enter, isNot(contains('RDW_FRAME')));
    expect(enter, isNot(contains('RedrawNonClientArea(')));
  });

  test(
    'Windows completes the transition after the resized player frame',
    () {
      final source = File(
        'lib/modules/live_room/player/player_controller.dart',
      ).readAsStringSync();
      final enterStart = source.indexOf('Future<void> enterFullScreen()');
      final enterEnd = source.indexOf(
        'Future<void> restoreFullScreenSystemUi()',
        enterStart,
      );
      final enterFullScreen = source.substring(enterStart, enterEnd);
      final desktopStart = enterFullScreen.indexOf(
        "Log.d('Desktop fullscreen: enter start')",
      );
      final desktopEnter = enterFullScreen.substring(desktopStart);
      final frame = desktopEnter.indexOf('WidgetsBinding.instance.endOfFrame');
      final complete = desktopEnter.indexOf('completeEnter()');
      final liveRoom = File(
        'lib/modules/live_room/live_room_controller.dart',
      ).readAsStringSync();
      final metrics = liveRoom.substring(
        liveRoom.indexOf('void didChangeMetrics()'),
        liveRoom.indexOf('void didChangeAppLifecycleState('),
      );
      expect(metrics, contains('applyPendingWindowsFullscreen()'));
      expect(frame, greaterThanOrEqualTo(0));
      expect(complete, greaterThan(frame));
    },
  );
}
