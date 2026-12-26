import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/widgets/sync_mode_dialog.dart';

void main() {
  testWidgets('sync mode fallback distinguishes merge, overwrite and cancel',
      (tester) async {
    bool? result;
    var completed = false;
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () async {
              result = await chooseSyncMode('关注');
              completed = true;
            },
            child: const Text('打开'),
          );
        }),
      ),
    ));

    Future<void> choose(String label) async {
      completed = false;
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('同步关注'), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    }

    await choose('合并');
    expect(result, isFalse);
    await choose('覆盖');
    expect(result, isTrue);
    await choose('取消');
    expect(result, isNull);
  });
}
