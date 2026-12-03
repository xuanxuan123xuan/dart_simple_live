import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/live_room/live_room_danmaku_status.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  test('抖音离线进入不连接，开播后连接且持续直播不重复连接', () {
    expect(shouldStartDouyinDanmaku(null, LiveStatusState.offline), isFalse);
    expect(shouldStartDouyinDanmaku(null, LiveStatusState.unknown), isFalse);
    expect(shouldStartDouyinDanmaku(null, LiveStatusState.live), isTrue);
    expect(
      shouldStartDouyinDanmaku(
        LiveStatusState.offline,
        LiveStatusState.live,
      ),
      isTrue,
    );
    expect(
      shouldStartDouyinDanmaku(
        LiveStatusState.live,
        LiveStatusState.live,
      ),
      isFalse,
    );
  });

  test('Kuaishou status messages distinguish account and retry states', () {
    expect(
      kuaishouDanmakuStatusMessage(
        KuaishouDanmakuStatus.credentialUnavailable,
        hasCookie: false,
      ),
      contains('未登录'),
    );
    expect(
      kuaishouDanmakuStatusMessage(
        KuaishouDanmakuStatus.refreshingCredentials,
        hasCookie: true,
      ),
      contains('刷新'),
    );
    expect(
      kuaishouDanmakuStatusMessage(
        KuaishouDanmakuStatus.waitingForCooldown,
        hasCookie: true,
      ),
      contains('冷却'),
    );
    expect(
      kuaishouDanmakuStatusMessage(
        KuaishouDanmakuStatus.credentialRetryExhausted,
        hasCookie: true,
      ),
      contains('重试已耗尽'),
    );
    expect(
      kuaishouDanmakuStatusMessage(
        KuaishouDanmakuStatus.reconnectExhausted,
        hasCookie: true,
      ),
      contains('重连已耗尽'),
    );
  });

  test('canceled Kuaishou credential requests are not network failures', () {
    expect(
      isKuaishouRequestCancellationMessage('KuaishouRequestCanceledError: canceled'),
      isTrue,
    );
    expect(
      isKuaishouRequestCancellationMessage('服务器连接失败: timeout'),
      isFalse,
    );
  });
}
