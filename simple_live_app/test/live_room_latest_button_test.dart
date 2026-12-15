import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _ChatPage extends LiveRoomPage {
  const _ChatPage(this.controller);

  @override
  final LiveRoomController controller;

  @override
  Widget buildMessageItem(LiveMessage message) =>
      SizedBox(height: 48, child: Text(message.message));
}

void main() {
  tearDown(Get.reset);

  testWidgets('滚离底部后可通过鸿蒙操作按钮回到最新消息', (tester) async {
    Get.put<AppSettingsController>(_Settings());
    final room = LiveRoomController(
      pRoomId: 'room',
      pSite:
          Site(id: Constant.kHuya, name: '虎牙', logo: '', liveSite: HuyaSite()),
    );
    room.messages.assignAll(List.generate(
        40,
        (i) => LiveMessage(
              type: LiveMessageType.chat,
              userName: '主播',
              message: '消息$i',
              color: LiveMessageColor.white,
            )));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: _ChatPage(room).buildChatList()),
    ));
    final scroll = room.scrollController;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('最新'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, greaterThan(24));
    expect(
        find.ancestor(of: find.text('最新'), matching: find.byType(GlassSurface)),
        findsOneWidget);
    await tester.tap(find.text('最新'));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, 0);
    expect(find.text('最新'), findsNothing);
    expect(find.text('消息39'), findsOneWidget);
  });
}
