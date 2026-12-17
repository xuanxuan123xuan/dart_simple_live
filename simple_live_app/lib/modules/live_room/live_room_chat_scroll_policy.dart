import 'package:flutter/rendering.dart';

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
