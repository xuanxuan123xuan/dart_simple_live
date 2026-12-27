import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/search/search_toolbar.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';

void main() {
  for (final withLogo in [false, true]) {
    testWidgets(
        'keeps the query left aligned and switches modes (logo: $withLogo)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = TextEditingController(text: 'test');
      addTearDown(controller.dispose);
      var mode = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            titleSpacing: 8,
            title: StatefulBuilder(
              builder: (_, setState) => SearchToolbar(
                controller: controller,
                mode: mode,
                onModeChanged: (value) => setState(() => mode = value),
                onSearch: () {},
                trailing: withLogo ? const SizedBox(width: 36) : null,
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final field = find.byType(EditableText);
      final centerY = tester.getCenter(find.byIcon(Icons.search)).dy;
      expect(tester.getCenter(field).dy, closeTo(centerY, 1));
      expect(tester.widget<EditableText>(field).textAlign, TextAlign.start);
      await tester.tap(find.text('房间'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byIcon(Icons.check_rounded)).dy,
          greaterThan(tester.getBottomLeft(field).dy));
      await tester.tap(find.text('主播'));
      await tester.pumpAndSettle();
      expect(mode, 1);
      expect(controller.text, 'test');
      expect(tester.getCenter(field).dy, closeTo(centerY, 1));
    });
  }

  testWidgets('fallback toolbar avoids live backdrop sampling', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: SearchToolbar(
            controller: controller,
            mode: 0,
            onModeChanged: (_) {},
            onSearch: () {},
          ),
        ),
      ),
    ));

    final surface = tester.widget<GlassSurface>(find.byType(GlassSurface));
    expect(surface.liveBackdrop, isFalse);
  });
}
