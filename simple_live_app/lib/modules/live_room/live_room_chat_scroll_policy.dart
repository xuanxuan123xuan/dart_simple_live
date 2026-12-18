import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class ChatScrollController extends ScrollController {
  bool _followingMessages = false;
  bool get followingMessages => _followingMessages;

  void jumpToLatest() {
    if (!hasClients) return;
    // jumpTo 同步发出滚动通知。若它打断了手势或惯性滚动，仍需让
    // 滚动条收到结束通知，启动淡出计时。
    _followingMessages = !position.isScrollingNotifier.value;
    try {
      jumpTo(position.maxScrollExtent);
    } finally {
      _followingMessages = false;
    }
  }
}

bool updateChatAutoScrollDisabled({
  required bool currentlyDisabled,
  required ScrollDirection userScrollDirection,
  required bool isNearBottom,
}) {
  if (userScrollDirection == ScrollDirection.forward) {
    return true;
  }
  // 只有用户向下滚动到末尾时才恢复自动滚动。消息新增或列表截断
  // 触发的空闲通知不能改变用户已经选择的滚动位置。
  if (userScrollDirection == ScrollDirection.reverse && isNearBottom) {
    return false;
  }
  return currentlyDisabled;
}
