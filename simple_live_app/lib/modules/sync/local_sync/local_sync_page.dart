import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/sync/local_sync/local_sync_controller.dart';
import 'package:simple_live_app/modules/sync/local_sync/xiaohongshu_discovery_relay_page.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class LocalSyncPage extends GetView<LocalSyncController> {
  const LocalSyncPage({super.key});

  static const _relayTitle = '小红书直播发现';
  static const _relaySubtitle = '将本机的小红书公开直播列表提供给电视';
  static const _help = '局域网同步需要两台设备在同一 Wi-Fi/局域网；跨网络请使用远程房间同步或 WebDAV。';

  void _openRelay() => Get.to(() => const XiaohongshuDiscoveryRelayPage());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PageBar(
        '局域网数据同步',
        actions: [
          BarAction('信息', 'qrcode', controller.showInfo,
              icon: Icons.qr_code, showLabel: true),
        ],
      ),
      body: IosNativeList.preferFlutter ? _buildFallback() : _buildNativeForm(),
    );
  }

  Widget _buildNativeForm() => ListenableBuilder(
        listenable: controller.addressController,
        builder: (context, fallback) => Obx(() {
          final sync = SyncService.instance;
          final clients = {
            for (final client in sync.scanClients)
              'client:${client.address}': client,
          };
          final devices = '已发现设备(${clients.length})';
          return IosNativeList(
            dark: Theme.of(context).brightness == Brightness.dark,
            bottomInset: MediaQuery.paddingOf(context).bottom,
            items: [
              {
                'id': 'address',
                'kind': 'text',
                'label': '客户端地址',
                'placeholder': '请输入地址或扫码自动填写',
                'keyboard': 'url',
                'value': controller.addressController.text,
              },
              const {
                'id': 'scan',
                'kind': 'button',
                'label': '扫一扫',
                'symbol': 'qrcode.viewfinder'
              },
              const {'id': 'connect', 'kind': 'button', 'label': '连接'},
              if (SyncService.supportsXiaohongshuDiscoveryRelay)
                const {
                  'id': 'relay',
                  'label': _relayTitle,
                  'subtitle': _relaySubtitle,
                  'symbol': 'tv',
                },
              {
                'id': 'refresh',
                'kind': 'button',
                'label': '刷新',
                'symbol': 'arrow.clockwise',
                'section': devices,
              },
              for (final entry in clients.entries)
                {
                  'id': entry.key,
                  'label': entry.value.name,
                  'subtitle': entry.value.address,
                  'section': devices,
                },
              const {'id': 'help', 'kind': 'info', 'label': _help},
            ],
            onEvent: (id, event, value) {
              if (id == 'address' && value is String) {
                if (event == 'change' || event == 'submit') {
                  controller.addressController.text = value;
                }
                if (event == 'submit') controller.connect();
              } else if (event == 'tap') {
                switch (id) {
                  case 'connect':
                    controller.connect();
                  case 'scan':
                    controller.toScanQr();
                  case 'refresh':
                    sync.refreshClients();
                  case 'relay':
                    _openRelay();
                  default:
                    final client = clients[id];
                    if (client != null) controller.connectClient(client);
                }
              }
            },
            fallback: fallback!,
          );
        }),
        child: _buildFallback(),
      );

  Widget _buildFallback() => ListView(
        padding: AppStyle.edgeInsetsA12,
        children: [
          SettingsCard(
            child: Padding(
              padding: AppStyle.edgeInsetsA12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller.addressController,
                    onSubmitted: (e) {
                      controller.connect();
                    },
                    decoration: InputDecoration(
                      labelText: '客户端地址',
                      hintText: '请输入地址或扫码自动填写',
                      contentPadding: AppStyle.edgeInsetsH12,
                      border: const OutlineInputBorder(),
                      suffixIcon: Visibility(
                        visible: Platform.isAndroid || Platform.isIOS,
                        child: TextButton.icon(
                          onPressed: controller.toScanQr,
                          icon: const Icon(Remix.qr_scan_line),
                          label: const Text("扫一扫"),
                        ),
                      ),
                    ),
                  ),
                  AppStyle.vGap12,
                  ElevatedButton(
                    onPressed: () {
                      controller.connect();
                    },
                    child: const Text("连接"),
                  ),
                ],
              ),
            ),
          ),
          if (SyncService.supportsXiaohongshuDiscoveryRelay) ...[
            AppStyle.vGap12,
            SettingsCard(
              child: ListTile(
                leading: const Icon(Icons.live_tv_outlined),
                title: const Text(_relayTitle),
                subtitle: const Text(_relaySubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openRelay,
              ),
            ),
          ],
          AppStyle.vGap12,
          ListTile(
            title: Obx(
              () => Text(
                "已发现设备(${SyncService.instance.scanClients.length})",
                style: Get.textTheme.titleSmall,
              ),
            ),
            visualDensity: VisualDensity.compact,
            contentPadding: AppStyle.edgeInsetsH12,
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                SyncService.instance.refreshClients();
              },
              icon: const Icon(Icons.refresh),
            ),
          ),
          SettingsCard(
            child: Obx(
              () => ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                separatorBuilder: (BuildContext context, int index) =>
                    AppStyle.divider,
                itemCount: SyncService.instance.scanClients.length,
                itemBuilder: (BuildContext context, int index) {
                  var client = SyncService.instance.scanClients[index];
                  return ListTile(
                    title: Text(client.name),
                    subtitle: Text(client.address),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      controller.connectClient(client);
                    },
                  );
                },
              ),
            ),
          ),
          AppStyle.vGap12,
          const Text(
            _help,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.grey,
              fontSize: 14,
            ),
          ),
        ],
      );
}
