import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// JSON bridge consumed by the ArkUI home shell.
class OhosNativeHomeBridge {
  static const channel = MethodChannel('simple_live/native_home');
  static bool _bound = false;

  static void bind() {
    if (_bound) return;
    _bound = true;
    channel.setMethodCallHandler(_onMethodCall);
    channel.invokeMethod<void>('ready');
  }

  /// Keeps the ArkUI home shell in sync with the app-level appearance choice.
  ///
  /// The native shell owns the actual HarmonyOS material, so Flutter cannot
  /// render this with BackdropFilter and still get the system's refraction and
  /// edge lighting. The value is deliberately the stable storage string used
  /// by [AppGlassMode].
  static void setGlassMode(String storageValue) {
    if (!_bound) return;
    unawaited(
      channel.invokeMethod<void>('setGlassMode', storageValue).catchError((_) {
        // The native home can be hidden while Flutter is starting. A later
        // setting change or process restart will send the value again.
      }),
    );
  }

  static Future<dynamic> _onMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'getSnapshot':
        return jsonEncode(await snapshot());
      case 'refresh':
        return jsonEncode(await snapshot(refresh: true));
      case 'openRoom':
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final site = Sites.allSites[args['siteId']?.toString()];
        final roomId = args['roomId']?.toString() ?? '';
        if (site != null && roomId.isNotEmpty) {
          await channel.invokeMethod<void>('setFlutterVisible', true);
          await AppNavigator.toLiveRoomDetail(site: site, roomId: roomId);
          await channel.invokeMethod<void>('setFlutterVisible', false);
        }
        return null;
      case 'navigate':
        final args = call.arguments is Map
            ? Map<String, dynamic>.from(call.arguments as Map)
            : <String, dynamic>{'destination': call.arguments?.toString() ?? 'home'};
        final destination = args['destination']?.toString() ?? 'home';
        await channel.invokeMethod<void>('setFlutterVisible', true);
        if (destination == 'history') await AppNavigator.toHistory();
        if (destination == 'follow') await Get.toNamed(RoutePath.kFollowUser);
        if (destination == 'settings') await Get.toNamed(RoutePath.kSettings);
        if (destination == 'accounts') await Get.toNamed(RoutePath.kSettingsAccount);
        if (destination == 'backup') await Get.toNamed(RoutePath.kSync);
        if (destination == 'help') await Get.toNamed(RoutePath.kHelp);
        if (destination == 'update') await Get.toNamed(RoutePath.kAppUpdate);
        if (destination == 'search') await Get.toNamed(RoutePath.kSearch);
        await channel.invokeMethod<void>('setFlutterVisible', false);
        // Category navigation is handled by the native site filter for now.
        return null;
      default:
        throw MissingPluginException();
    }
  }

  static Future<Map<String, dynamic>> snapshot({bool refresh = false}) async {
    final db = DBService.instance;
    final follow = db.getFollowList().map(_followJson).toList(growable: false);
    final history = db.getHistores().take(50).map(_historyJson).toList(growable: false);
    final recommendations = <Map<String, dynamic>>[];
    for (final site in Sites.supportSites.take(3)) {
      try {
        final result = await site.liveSite.getRecommendRooms(page: 1);
        recommendations.addAll(result.items.take(12).map((item) => {
              'siteId': site.id,
              'siteName': site.name,
              'roomId': item.roomId,
              'title': item.title,
              'cover': item.cover,
              'anchorName': item.userName,
              'coverUrl': item.cover,
              'viewerCount': item.online,
              'isLive': true,
            }));
      } catch (_) {}
    }
    return {
      'version': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'sites': Sites.supportSites.map((site) => {'id': site.id, 'name': site.name}).toList(growable: false),
      'recommend': recommendations,
      'follow': follow,
      'history': history,
    };
  }

  static Map<String, dynamic> _followJson(FollowUser item) => {
        'siteId': item.siteId,
        'siteName': Sites.allSites[item.siteId]?.name ?? item.siteId,
        'roomId': item.roomId,
        'title': item.roomTitle.isNotEmpty ? item.roomTitle : item.userName,
        'anchorName': item.userName,
        'coverUrl': item.roomCover.isNotEmpty ? item.roomCover : item.face,
        'viewerCount': 0,
        'isLive': item.liveStatus.value == 2,
      };

  static Map<String, dynamic> _historyJson(History item) => {
        'siteId': item.siteId,
        'siteName': Sites.allSites[item.siteId]?.name ?? item.siteId,
        'roomId': item.roomId,
        'title': item.userName,
        'anchorName': item.userName,
        'coverUrl': item.face,
        'viewerCount': 0,
        'isLive': false,
      };

  static void dispose() {
    channel.setMethodCallHandler(null);
    _bound = false;
  }
}
