import 'dart:async';

import 'package:simple_live_core/src/model/live_message.dart';

class LiveDanmaku {
  Function(LiveMessage msg)? onMessage;
  Function(String msg)? onClose;
  Function()? onReady;

  /// 不影响连接的提示（例如"已订阅但房间里暂无弹幕"）。
  ///
  /// 与 `onClose` 分开：这类信息既不是断线也不是错误，走 `onClose` 会触发
  /// 各界面的重连/报错样式。默认未接线，实现方自行决定是否发送。
  Function(String msg)? onNotice;

  /// 心跳时间
  int heartbeatTime = 0;

  /// 发生心跳
  void heartbeat() {}

  /// 开始接收信息
  Future start(dynamic args) {
    return Future.value();
  }

  /// 停止接收信息
  Future stop() {
    return Future.value();
  }
}
