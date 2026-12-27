import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/glass_quality_policy.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/app_update_service.dart';
import 'package:simple_live_app/services/cache_service.dart';
import 'package:simple_live_app/widgets/glass/glass_surface.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';

class MinePage extends StatefulWidget {
  const MinePage({Key? key}) : super(key: key);

  @override
  State<MinePage> createState() => _MinePageState();
}

class _MinePageState extends State<MinePage> {
  String _cacheSize = "计算中...";
  bool _isClearingCache = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshCacheSize());
  }

  Future<void> _refreshCacheSize() async {
    try {
      final size = await CacheService.getCacheSize();
      if (mounted) {
        setState(() => _cacheSize = CacheService.formatBytes(size));
      }
    } catch (e) {
      Log.logPrint("读取缓存大小失败: $e");
      if (mounted) {
        setState(() => _cacheSize = "未知");
      }
    }
  }

  Future<void> _clearCache() async {
    if (_isClearingCache) {
      return;
    }

    await _refreshCacheSize();
    if (!mounted) return;
    final confirmed = await Utils.showAlertDialog(
      "当前缓存占用 $_cacheSize。\n\n将清理临时文件和图片缓存，不会删除账号、关注、观看记录或设置。",
      title: "清理缓存",
      confirm: "清理",
    );
    if (!confirmed || !mounted) {
      return;
    }

    setState(() => _isClearingCache = true);
    SmartDialog.showLoading(msg: "正在清理缓存...");
    try {
      final result = await CacheService.clearCache();
      await _refreshCacheSize();
      if (result.failedEntries == 0) {
        SmartDialog.showToast(
          "已清理 ${CacheService.formatBytes(result.clearedBytes)} 缓存",
        );
      } else {
        SmartDialog.showToast("缓存已清理，${result.failedEntries} 个占用中的文件未能删除");
      }
    } catch (e) {
      Log.logPrint("清理缓存失败: $e");
      SmartDialog.showToast("清理缓存失败");
      await _refreshCacheSize();
    } finally {
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (mounted) {
        setState(() => _isClearingCache = false);
      }
    }
  }

  void _open(String id) {
    switch (id) {
      case 'about':
        Get.toNamed(RoutePath.kAbout);
      case 'history':
        AppNavigator.toHistory();
      case 'recordings':
        Get.toNamed(RoutePath.kRecordings);
      case 'accounts':
        Get.toNamed(RoutePath.kSettingsAccount);
      case 'sync':
        Get.toNamed(RoutePath.kSync);
      case 'settings':
        Get.toNamed(RoutePath.kSettings);
      case 'cache':
        unawaited(_clearCache());
      case 'help':
        Get.toNamed(RoutePath.kHelp);
      case 'update':
        Get.toNamed(RoutePath.kAppUpdate);
    }
  }

  static const _rows = [
    (id: 'about', label: 'Simple Live', symbol: '', icon: Icons.info_outline),
    (
      id: 'history',
      label: '观看记录',
      symbol: 'clock.arrow.circlepath',
      icon: Remix.history_line
    ),
    (
      id: 'recordings',
      label: '录制文件',
      symbol: 'film',
      icon: Icons.video_library_outlined
    ),
    (
      id: 'accounts',
      label: '账号管理',
      symbol: 'person.crop.circle',
      icon: Remix.account_circle_line
    ),
    (
      id: 'sync',
      label: '数据与同步',
      symbol: 'arrow.triangle.2.circlepath',
      icon: Icons.devices
    ),
    (
      id: 'settings',
      label: '设置',
      symbol: 'gearshape',
      icon: Remix.settings_3_line
    ),
    (
      id: 'cache',
      label: '清理缓存',
      symbol: 'trash',
      icon: Remix.delete_bin_6_line
    ),
    (
      id: 'help',
      label: '帮助与排障',
      symbol: 'questionmark.circle',
      icon: Remix.question_line
    ),
    (
      id: 'update',
      label: '检查更新',
      symbol: 'arrow.clockwise',
      icon: Remix.refresh_line
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final iconTint = MediaQuery.highContrastOf(context)
        ? null
        : (ListTileTheme.of(context).iconColor ??
                Theme.of(context).colorScheme.onSurfaceVariant)
            .toARGB32();
    final logo =
        dark ? 'assets/images/logo_dark.png' : 'assets/images/logo.png';
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Get.isDarkMode
          ? SystemUiOverlayStyle.light
              .copyWith(systemNavigationBarColor: Colors.transparent)
          : SystemUiOverlayStyle.dark
              .copyWith(systemNavigationBarColor: Colors.transparent),
      child: SafeArea(
        bottom: false,
        child: Obx(() {
          final hasUpdate = AppUpdateService.instance.updateAvailable.value;
          if (IosNativeList.preferFlutter) {
            return _buildFallback(logo, bottomInset, hasUpdate);
          }
          return IosNativeList(
            grouped: false,
            dark: dark,
            bottomInset: bottomInset,
            items: [
              for (final row in _rows)
                {
                  'id': row.id,
                  'label': row.label,
                  'disclosure': true,
                  if (row.id == 'about') ...{
                    'asset': logo,
                    'subtitle': '简简单单看直播',
                  } else ...{
                    if (iconTint != null) 'iconTint': iconTint,
                    if (row.icon.fontFamily case final String family)
                      'iconFamily': family,
                    'iconCode': row.icon.codePoint,
                    // Older hosts and builds without the font use SF Symbols.
                    'symbol': row.symbol,
                  },
                  if (row.id == 'cache') ...{
                    'subtitle': _isClearingCache ? '正在清理缓存…' : _cacheSize,
                    'enabled': !_isClearingCache,
                  },
                  if (row.id == 'update') 'badge': hasUpdate,
                },
            ],
            onEvent: (id, event, _) {
              if (event == 'tap') _open(id);
            },
            fallback: Builder(
              builder: (_) => _buildFallback(logo, bottomInset, hasUpdate),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildFallback(String logo, double bottomInset, bool hasUpdate) {
    final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final about = ListTile(
      leading: Image.asset(logo, width: 56, height: 56),
      title: Text(_rows.first.label, style: const TextStyle(height: 1)),
      subtitle: const Text('简简单单看直播'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _open('about'),
    );
    final list = ListView(
      primary: false,
      // Let rows scroll behind the floating bar while keeping the last
      // row clear of it at the end of the list.
      padding: AppStyle.edgeInsetsA4.copyWith(bottom: bottomInset),
      children: [
        AppStyle.vGap12,
        if (ios)
          about
        else
          GlassSurface(
            role: GlassSurfaceRole.content,
            radius: 20,
            child: about,
          ),
        for (final row in _rows.skip(1)) ...[
          Divider(indent: 12, endIndent: 12, color: Colors.grey.withAlpha(25)),
          ListTile(
            leading: row.id == 'update' && hasUpdate
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(row.icon),
                      const Positioned(
                        right: -2,
                        top: -2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: Colors.red, shape: BoxShape.circle),
                          child: SizedBox(width: 8, height: 8),
                        ),
                      ),
                    ],
                  )
                : Icon(row.icon),
            title: Text(row.label),
            trailing: row.id == 'cache' && _isClearingCache
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: row.id == 'cache' && _isClearingCache
                ? null
                : () => _open(row.id),
          ),
        ],
      ],
    );
    // Paint ink above IndexedPage's opaque background during the handshake
    // and on devices that use the Flutter list.
    return ios ? Material(type: MaterialType.transparency, child: list) : list;
  }
}
