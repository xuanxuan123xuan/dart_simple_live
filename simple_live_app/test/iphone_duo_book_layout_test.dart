import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';

// Exercise the live room's real pane layout without starting a media backend.
class _Room extends LiveRoomPage {
  const _Room();

  @override
  Widget buildMediaPlayer() => const SizedBox.expand(key: ValueKey('video'));

  @override
  Widget buildMessageArea() =>
      const Expanded(child: SizedBox.expand(key: ValueKey('chat')));

  @override
  Widget buildBottomActions(BuildContext context) => const SizedBox(
      width: double.infinity, height: 48, key: ValueKey('actions'));
}

void main() {
  const topBottom = IphoneDuoLayoutState(
    kind: IphoneDuoLayoutKind.verticalBook,
    supported: true,
    divisionFrame: Rect.fromLTWH(0, 380, 600, 20),
    primaryPane: Rect.fromLTWH(0, 0, 600, 380),
    secondaryPane: Rect.fromLTWH(0, 400, 600, 400),
  );
  const leftRight = IphoneDuoLayoutState(
    kind: IphoneDuoLayoutKind.horizontalSplit,
    supported: true,
    divisionFrame: Rect.fromLTWH(380, 0, 20, 600),
    primaryPane: Rect.fromLTWH(0, 0, 380, 600),
    secondaryPane: Rect.fromLTWH(400, 0, 400, 600),
  );
  final video = find.byKey(const ValueKey('video'));
  final chat = find.byKey(const ValueKey('chat'));
  final actions = find.byKey(const ValueKey('actions'));

  Future<void> mount(WidgetTester tester, IphoneDuoLayoutState layout) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        layout.isVerticalBookMode ? const Size(600, 800) : const Size(800, 600);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      tester.view.resetPadding();
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (context) => const _Room()
                .buildBookModeUI(context, layout, fullscreen: true)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('rotating book mode preserves video and leaves the hinge clear',
      (tester) async {
    await mount(tester, topBottom);
    expect(tester.getRect(video), topBottom.primaryPane);
    expect(tester.getRect(chat), const Rect.fromLTWH(0, 400, 600, 352));
    expect(tester.getRect(actions), const Rect.fromLTWH(0, 752, 600, 48));
    final original = tester.element(video);

    await mount(tester, leftRight);
    expect(tester.getRect(video), leftRight.primaryPane);
    expect(tester.getRect(chat), const Rect.fromLTWH(400, 0, 400, 552));
    expect(tester.getRect(actions), const Rect.fromLTWH(400, 552, 400, 48));
    expect(tester.element(video), same(original));
  });

  testWidgets('right pane respects the top system inset', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 32);
    await mount(tester, leftRight);
    expect(tester.getTopLeft(chat), const Offset(400, 32));
  });
}
