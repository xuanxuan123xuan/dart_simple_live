import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 斗鱼等站点的 FLV 地址带会过期的鉴权参数，锁住「播放中断后第一次恢复就必须换新
/// 地址」这条行为。
///
/// 实测依据（2026-12-05 有线网，房间 6979222）：一条 HTTP-FLV 地址连续可读 **300 秒**
/// 后被服务端主动结束；**同一条地址立刻重连只能再拿到约 1.3MB 就结束**（即地址已作废，
/// 不是网络抖动）；重新取一条新地址又能再读 300 秒。所以「地址到期」是常态事件，
/// 恢复时必须重新取流。旧实现第一次恢复 `refreshUrls: false`（只有 `mediaErrorRetryCount
/// > 0` 才刷新），第一次重开必然还拿着那条刚作废的地址，于是白烧一次重试预算，用户侧
/// 表现为「每隔几分钟就缓冲一次」。
void main() {
  // 仓库 HEAD 是 mixed EOL，统一折成 \n 再断言，否则 CRLF 行会让多行字面量匹配不上。
  final controller = File(
    'lib/modules/live_room/live_room_controller.dart',
  ).readAsStringSync().replaceAll('\r\n', '\n');

  /// 取某个方法的函数体（仓库既有源码断言测试用的同一套切法：到下一个 `\n  }` 为止）。
  String methodBody(String signature) {
    final start = controller.indexOf(signature);
    expect(start, greaterThanOrEqualTo(0), reason: '未找到方法 $signature');
    final end = controller.indexOf('\n  }', start);
    expect(end, greaterThan(start), reason: '方法 $signature 体未闭合');
    return controller.substring(start, end);
  }

  for (final entry in const {
    'Future<void> _handleMediaEnd(': '播放结束',
    'Future<void> _handleMediaError(': '播放失败',
  }.entries) {
    test('${entry.value}恢复在鸿蒙首次重试就刷新播放地址', () {
      final body = methodBody(entry.key);

      // 刷新仍按站点决定（不无条件刷新）。
      expect(body, contains('_shouldRefreshUrlsOnPlaybackRetry'));

      // 关键：鸿蒙首次恢复（retryCount == 0）也要刷新，否则重开还是那条作废地址。
      expect(
        body,
        contains('mediaErrorRetryCount > 0 || Utils.isOhos'),
        reason: '地址 300 秒就作废，第一次恢复必须换，不能等到第二次',
      );
      expect(
        body,
        isNot(contains('mediaErrorRetryCount > 0 && _shouldRefreshUrls')),
        reason: '不能再回到「只有第二次才刷新」的写法',
      );

      // 线路轮换仍留在第二次：线路大概率是好的，先只换地址，避免一次小抖动就把用户
      // 从当前 CDN 上拽走。
      expect(
        body,
        contains('refreshUrls && mediaErrorRetryCount > 0'),
        reason: '轮换线路必须仍然只在第二次恢复发生',
      );
    });
  }

  test('过期地址判定只作用于带鉴权的站点', () {
    // 这条闸门列出「地址带短期鉴权、必须重取」的站点。新增站点时同步这里，不要图省事
    // 改成无条件刷新（B站等站的 m3u8 本身就是完整签名清单，重取会多打一次接口）。
    final gate = methodBody('bool get _shouldRefreshUrlsOnPlaybackRetry');
    expect(gate, contains('Constant.kDouyu'));
    expect(gate, contains('Constant.kHuya'));
    expect(gate, contains('Constant.kKuaishou'));
  });

  test('鸿蒙后台完成的恢复仍延后到回前台', () {
    // 上面的改动只动「刷新与否」，不能顺带动到后台续播的延后守卫：后台新建的
    // AVPlayer 起不了声。
    final end = methodBody('Future<void> _handleMediaEnd(');
    final error = methodBody('Future<void> _handleMediaError(');
    expect(end, contains('_deferOhosRecoveryToForeground("播放结束")'));
    expect(error, contains('_deferOhosRecoveryToForeground("播放失败")'));
    expect(
      end.indexOf('_deferOhosRecoveryToForeground("播放结束")'),
      lessThan(end.indexOf('super.mediaEnd();')),
    );
    expect(
      error.indexOf('_deferOhosRecoveryToForeground("播放失败")'),
      lessThan(error.indexOf('super.mediaError(error);')),
    );
  });
}
