import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_tv_app/widgets/tv_danmaku_view.dart';

void main() {
  group('TvDanmakuView.buildOption', () {
    test('keeps the TV font, area, scale and opacity values', () {
      final option = TvDanmakuView.buildOption(
        fontSize: 40,
        area: 0.25,
        duration: 10,
        opacity: 0.8,
        fontFamily: 'Microsoft YaHei',
      );

      expect(option.fontSize, 40);
      expect(option.area, 0.25);
      expect(option.duration, 10);
      expect(option.opacity, 0.8);
      expect(option.fontFamily, 'Microsoft YaHei');
      expect(option.lineHeight, TvDanmakuView.lineHeight);
      expect(option.emojiScale, TvDanmakuView.emojiScale);
    });

    test('keeps the 1.25 line height and 1.4 emoji scale', () {
      expect(TvDanmakuView.lineHeight, 1.25);
      expect(TvDanmakuView.emojiScale, 1.4);
    });
  });

  group('TvDanmakuView', () {
    testWidgets('renders the shared canvas with the given option',
        (tester) async {
      final option = TvDanmakuView.buildOption(
        fontSize: 40,
        area: 0.25,
        duration: 10,
        opacity: 1.0,
      );
      DanmakuController? canvasController;

      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 800,
              height: 450,
              child: TvDanmakuView(
                createdController: (controller) =>
                    canvasController = controller,
                option: option,
              ),
            ),
          ),
        ),
      );

      expect(find.byType(DanmakuScreen), findsOneWidget);
      final screen = tester.widget<DanmakuScreen>(find.byType(DanmakuScreen));
      expect(screen.option, same(option));
      expect(canvasController, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });
}
