import 'package:simple_live_app/app/constant.dart';

abstract final class SyncAccountType {
  static const bilibili = Constant.kBiliBili;
  static const douyin = Constant.kDouyin;
  static const kuaishou = Constant.kKuaishou;
  static const huya = Constant.kHuya;
  static const douyu = Constant.kDouyu;
  static const xiaohongshu = Constant.kXiaohongshu;

  static const legacy = {bilibili, douyin, kuaishou};
  static const values = {...legacy, huya, douyu, xiaohongshu};

  static String? parse(Object? raw) {
    final value = raw is String ? raw.trim().toLowerCase() : null;
    return values.contains(value) ? value : null;
  }

  static String? readCookie(Object? payload) {
    final cookie = payload is Map ? payload['cookie'] : null;
    return cookie is String && cookie.trim().isNotEmpty ? cookie.trim() : null;
  }

  // The legacy relay uses the Bilibili action for all providers. Nest newer
  // credentials so old receivers cannot mistake them for a Bilibili Cookie.
  static Map<String, Object?> credentialsEnvelope(String type, String cookie) =>
      {
        'accountType': type,
        'credentials': {'cookie': cookie},
      };
}
