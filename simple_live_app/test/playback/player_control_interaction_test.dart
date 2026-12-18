import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/player/player_control_interaction.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';

class _Player
    with
        PlayerMixin,
        PlayerStateMixin,
        PlayerDanmakuMixin,
        PlayerSystemMixin,
        PlayerGestureControlMixin {
  @override
  Future<void> enterFullScreen() async => fullScreenState.value = true;

  @override
  Future<void> exitFull() async => fullScreenState.value = false;

  @override
  Future<void> exitSmallWindow() async {
    smallWindowState.value = false;
    fullScreenState.value = false;
  }
}

void main() {
  late _Player player;

  Future<void> mount(WidgetTester tester) async {
    player = _Player();
    await tester.pumpWidget(GestureDetector(
      onLongPress: () {},
      onVerticalDragStart: (_) {},
      child: PlayerTapSurface(
        controlsVisible: () => player.showControlsState.value,
        onTap: player.onTap,
        onDoubleTap: player.onDoubleTap,
      ),
    ));
  }

  const center = Offset(400, 300);

  for (final smallWindow in [false, true]) {
    final mode = smallWindow ? 'small window' : 'fullscreen';
    testWidgets('desktop mouse double click exits $mode', (tester) async {
      player = _Player()
        ..fullScreenState.value = true
        ..smallWindowState.value = smallWindow;
      await tester.pumpWidget(buildDesktopPlayerWindow(
        smallWindow: smallWindow,
        child: GestureDetector(
          onPanStart: (_) {},
          onLongPress: () {},
          child: PlayerTapSurface(
            controlsVisible: () => player.showControlsState.value,
            onTap: player.onTap,
            onDoubleTap: player.onDoubleTap,
          ),
        ),
      ));
      await tester.tapAt(center, kind: PointerDeviceKind.mouse);
      expect(player.showControlsState.value, isTrue);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(center, kind: PointerDeviceKind.mouse);
      expect(player.fullScreenState.value, isFalse);
      expect(player.smallWindowState.value, isFalse);
      expect(player.showControlsState.value, isFalse);
    });
  }

  testWidgets('tap toggles on release, distant or late taps are independent',
      (tester) async {
    await mount(tester);
    final pointer = await tester.startGesture(center);
    expect(player.showControlsState.value, isFalse);
    await pointer.up();
    expect(player.showControlsState.value, isTrue);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(100, 300));
    expect(player.showControlsState.value, isFalse);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tapAt(const Offset(100, 300));
    expect(player.showControlsState.value, isTrue);
    expect(player.fullScreenState.value, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('double tap enters and exits with the previous control state',
      (tester) async {
    await mount(tester);
    for (final visible in [false, true]) {
      player.showControlsState.value = visible;
      await tester.tapAt(center);
      expect(player.showControlsState.value, !visible);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(center);
      expect(player.fullScreenState.value, !visible);
      expect(player.showControlsState.value, visible);
      expect(player.hideControlsTimer?.isActive ?? false, visible);
    }
    await tester.pump(const Duration(seconds: 5));
    expect(player.showControlsState.value, isFalse);
  });

  testWidgets('drag and long press after a tap never toggle fullscreen',
      (tester) async {
    await mount(tester);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.dragFrom(center, const Offset(0, 140));
    await tester.longPressAt(center);
    expect(player.fullScreenState.value, isFalse);
    expect(player.showControlsState.value, isTrue);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('bars reverse smoothly and stop intercepting hits on hide',
      (tester) async {
    var hits = 0;
    Widget bar(bool visible) => PlayerControlTransition(
          visible: visible,
          hiddenOffset: const Offset(0, 6),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => hits++,
            child: const SizedBox.expand(),
          ),
        );
    double opacity() => tester.widget<Opacity>(find.byType(Opacity)).opacity;
    await tester.pumpWidget(bar(false));
    expect(opacity(), 0);
    await tester.pumpWidget(bar(true));
    await tester.pump(const Duration(milliseconds: 40));
    final partial = opacity();
    expect(partial, inExclusiveRange(0, 1));
    await tester.tapAt(center);
    await tester.pumpWidget(bar(false));
    expect(opacity(), closeTo(partial, 0.001));
    await tester.tapAt(center);
    expect(hits, 1);
    await tester.pump(const Duration(milliseconds: 90));
    expect(opacity(), 0);
    await tester.pumpWidget(bar(true));
    await tester.pump(const Duration(milliseconds: 120));
    expect(opacity(), 1);
  });
}
