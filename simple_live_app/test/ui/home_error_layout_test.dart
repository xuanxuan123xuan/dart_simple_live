import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/modules/home/home_list_view.dart';
import 'package:simple_live_app/widgets/status/app_error_widget.dart';

class _FailedHomeController extends HomeListController {
  _FailedHomeController() : super(Sites.allSites[Constant.kKuaishou]!);

  int refreshes = 0;

  @override
  Future<void> refreshData() async {
    refreshes++;
    errorMsg.value = 'KuaishouCooldownError: 快手请求等待恢复探针';
    pageError.value = true;
  }
}

void main() {
  tearDown(Get.reset);

  testWidgets('home error stays centered after loading and rotation',
      (tester) async {
    final controller = _FailedHomeController();
    Get.put<HomeListController>(controller, tag: Constant.kKuaishou);
    await tester
        .runAsync(() => AssetLottie('assets/lotties/error.json').load());
    await tester.binding.setSurfaceSize(const Size(1194, 834));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(),
          body: const HomeListView(Constant.kKuaishou),
        ),
      ),
    );
    await tester.pumpAndSettle();

    void checkCenter() {
      final content = find.descendant(
        of: find.byType(AppErrorWidget),
        matching: find.byType(Column),
      );
      expect(
          tester.getCenter(content), tester.getCenter(find.byType(Scaffold)));
      expect(controller.scrollController.position.maxScrollExtent, 0);
    }

    checkCenter();
    await tester.binding.setSurfaceSize(const Size(834, 1194));
    await tester.pumpAndSettle();
    checkCenter();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpAndSettle();
    checkCenter();
    final before = controller.refreshes;
    await tester.tap(find.textContaining('点击刷新'));
    expect(controller.refreshes, before + 1);
  });
}
