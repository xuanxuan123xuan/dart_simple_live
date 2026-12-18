import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';

/// 横屏手机上底部弹窗的水平安全区处理。
///
/// 弹窗受 maxWidth 约束时两侧本来就有大片留白，不该再让开导航条 inset——
/// 否则内容被无谓地又缩一截，文字离弹窗边缘明显不贴。
void main() {
  setUp(() {
    Get.testMode = true;
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('narrow sheet on a landscape phone ignores the side nav inset',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    // 873x393 横屏手机，导航条在右侧占 48dp。
    tester.view.physicalSize = const Size(873, 393);
    tester.view.padding = const FakeViewPadding(right: 48);
    addTearDown(() {
      tester.view.resetPadding();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
    unawaitedSheet(
      Utils.showBottomSheet(
        title: 'Sheet title',
        showHeader: false,
        child: const ListTile(
          title: Text('Item', key: ValueKey<String>('sheet-title')),
          trailing: Icon(
            Icons.chevron_right,
            key: ValueKey<String>('sheet-trailing'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 弹窗 maxWidth 600，横屏 873 → 两侧各留白 136.5dp，远超 48dp 导航条，
    // 所以内容盒就是弹窗本身：136.5 → 736.5。
    // trailing 保持 ListTile 默认 24dp gutter → 712.5。
    final trailing = find.byKey(const ValueKey<String>('sheet-trailing'));
    expect(tester.getTopRight(trailing).dx, closeTo(712.5, 0.01));
    final title = find.byKey(const ValueKey<String>('sheet-title'));
    expect(tester.getTopLeft(title).dx, closeTo(152.5, 0.01));

    Get.back<void>();
    await tester.pumpAndSettle();
  });

  testWidgets('showModalBottomSheetSafe keeps its constrained width',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(873, 393);
    tester.view.padding = const FakeViewPadding(right: 48);
    addTearDown(() {
      tester.view.resetPadding();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Utils.showModalBottomSheetSafe<void>(
                context: context,
                constraints: const BoxConstraints(maxWidth: 600),
                useSafeArea: true,
                // 调用方不带 Material：route 自己要提供，否则 debug 断言抛。
                builder: (_) => Utils.bottomSheetSafeArea(
                  child: const ListTile(
                    title: Text('Item', key: ValueKey<String>('modal-title')),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // 弹窗 600 居中于 873 → 两侧各留 136.5dp，够躲开 48dp 导航条，
    // 内容不该再缩：左缘 136.5 + ListTile 16dp gutter = 152.5。
    final title = find.byKey(const ValueKey<String>('modal-title'));
    expect(tester.getTopLeft(title).dx, closeTo(152.5, 0.01));
    expect(tester.getSize(find.byType(ListTile)).width, closeTo(600, 0.01));
  });

  testWidgets('a full-width sheet still clears the side nav inset',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    // 窄屏：弹窗铺满屏宽，必须让开导航条。
    tester.view.physicalSize = const Size(500, 900);
    tester.view.padding = const FakeViewPadding(right: 48);
    addTearDown(() {
      tester.view.resetPadding();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
    unawaitedSheet(
      Utils.showBottomSheet(
        title: 'Sheet title',
        showHeader: false,
        child: const ListTile(
          trailing: Icon(
            Icons.chevron_right,
            key: ValueKey<String>('sheet-trailing'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 内容盒 0 → 452（让开 48dp），trailing 再留 24dp gutter → 428。
    final trailing = find.byKey(const ValueKey<String>('sheet-trailing'));
    expect(tester.getTopRight(trailing).dx, closeTo(428, 0.01));

    Get.back<void>();
    await tester.pumpAndSettle();
  });

  testWidgets(
      'a multiline editor scrolls above a landscape keyboard and returns text',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 360);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    final result = Utils.showDialogSafe<String>(
      context: Get.context!,
      builder: (context) => AlertDialog(
        title: const Text('编辑'),
        content: const TextField(minLines: 8, maxLines: 12),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, 'saved'),
              child: const Text('保存')),
        ],
      ),
    );
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 185);
    await tester.pumpAndSettle();
    expect(
        MediaQuery.viewInsetsOf(tester.element(find.byType(TextField))).bottom,
        0);
    await tester.ensureVisible(find.text('保存'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('保存')).dy, lessThanOrEqualTo(175));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(await result, 'saved');
  });

  testWidgets('typed sheet returns a selection and ignores early barrier taps',
      (tester) async {
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    final result = Utils.showBottomSheet<String>(
      title: '选择',
      child: TextButton(
          onPressed: () => Get.back(result: 'selected'),
          child: const Text('选项')),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('选项'), findsOneWidget);
    await tester.tap(find.text('选项'));
    await tester.pumpAndSettle();
    expect(await result, 'selected');
  });
}

void unawaitedSheet(Future<dynamic> future) {
  future.ignore();
}
