import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/widgets/live_room_scroll_fade.dart';

void main() {
  testWidgets('only the top edge fades as content scrolls out of view',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final boundary = GlobalKey();

    Future<void> show(double height) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 100,
            child: RepaintBoundary(
              key: boundary,
              child: LiveRoomScrollFade(
                child: ListView(
                  controller: controller,
                  children: [Container(height: height, color: Colors.blue)],
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<List<int>?> alphaSamples() => tester.runAsync(() async {
          final render = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(boundary),
          );
          final image = await render.toImage();
          try {
            final data =
                await image.toByteData(format: ui.ImageByteFormat.rawRgba);
            return [
              for (final y in [0, 10, 20, 99])
                data!.getUint8((y * image.width + 50) * 4 + 3),
            ];
          } finally {
            image.dispose();
          }
        });

    await show(400);
    expect(await alphaSamples(), everyElement(255));
    await tester.drag(find.byType(ListView), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(await alphaSamples(),
        [lessThan(15), inInclusiveRange(110, 150), 255, 255]);

    controller.jumpTo(10);
    await tester.pumpAndSettle();
    expect(await alphaSamples(), [inInclusiveRange(110, 150), 255, 255, 255]);
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(await alphaSamples(), everyElement(255));

    controller.jumpTo(100);
    await tester.pumpAndSettle();
    await show(100);
    expect(await alphaSamples(), everyElement(255));
  });
}
