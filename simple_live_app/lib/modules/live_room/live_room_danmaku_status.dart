import 'package:simple_live_core/simple_live_core.dart';

/// Connect on initial live entry or after an offline room becomes live.
/// Polling an already-live room must not create duplicate connections.
bool shouldStartDouyinDanmaku(
  LiveStatusState? previous,
  LiveStatusState current,
) =>
    current == LiveStatusState.live && previous != LiveStatusState.live;

String kuaishouDanmakuStatusMessage(
  KuaishouDanmakuStatus status, {
  required bool hasCookie,
}) {
  return switch (status) {
    KuaishouDanmakuStatus.idle => '',
    KuaishouDanmakuStatus.connecting => '正在连接弹幕服务器',
    KuaishouDanmakuStatus.connected => '弹幕服务器连接成功',
    KuaishouDanmakuStatus.reconnecting => '弹幕连接已断开，正在重连',
    KuaishouDanmakuStatus.refreshingCredentials => '正在刷新快手弹幕凭证',
    KuaishouDanmakuStatus.waitingForCooldown => '快手请求冷却中，等待恢复后重试',
    KuaishouDanmakuStatus.credentialUnavailable => hasCookie
        ? '快手账号或 Cookie 不可用，请重新登录后重试'
        : '快手未登录，弹幕需要 Cookie，请打开快手登录页面',
    KuaishouDanmakuStatus.credentialRetryExhausted =>
      '快手弹幕凭证重试已耗尽，请刷新直播间或重新登录',
    KuaishouDanmakuStatus.reconnectExhausted =>
      '快手弹幕重连已耗尽，请刷新直播间或重新登录',
  };
}

bool isKuaishouDanmakuStatusMessageHandled(KuaishouDanmakuStatus status) {
  return status == KuaishouDanmakuStatus.refreshingCredentials ||
      status == KuaishouDanmakuStatus.waitingForCooldown ||
      status == KuaishouDanmakuStatus.credentialUnavailable ||
      status == KuaishouDanmakuStatus.credentialRetryExhausted ||
      status == KuaishouDanmakuStatus.reconnectExhausted;
}

bool isKuaishouRequestCancellationMessage(String message) {
  final normalized = message.toLowerCase();
  return normalized.contains('requestcanceled') ||
      normalized.contains('request canceled') ||
      normalized.contains('请求已取消') ||
      normalized.contains('请求作用域已取消') ||
      normalized.contains('弹幕凭证请求已取消');
}
