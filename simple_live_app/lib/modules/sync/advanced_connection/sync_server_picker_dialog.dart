import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

class SyncServerPickerDialog extends StatefulWidget {
  const SyncServerPickerDialog({super.key, this.useNative = false});

  final bool useNative;

  static Future<String?> show(BuildContext context) {
    if (IosNativeList.available) {
      return IosListPanel.show<String>(
        context,
        child: const SyncServerPickerDialog(useNative: true),
      );
    }
    return Utils.showDialogSafe<String>(
      context: context,
      builder: (_) => const SyncServerPickerDialog(),
    );
  }

  @override
  State<SyncServerPickerDialog> createState() => _SyncServerPickerDialogState();
}

class _SyncServerPickerDialogState extends State<SyncServerPickerDialog> {
  static const _probeHelp = '探测按当前同步代理配置进行；workers.dev 站点需代理，国内站点可直连。';
  static const _customTitle = '自定义同步服务地址';
  static const _customHint = '输入 ws:// 或 wss:// 开头的地址';
  final Map<String, SyncServerProbeResult?> _results = {};

  @override
  void initState() {
    super.initState();
    for (final preset in SignalRService.kServerPresets) {
      _probe(preset.wsUrl);
    }
  }

  Future<void> _probe(String wsUrl) async {
    setState(() => _results[wsUrl] = null);
    final result = await SignalRService.probeServer(wsUrl);
    if (!mounted) return;
    setState(() => _results[wsUrl] = result);
  }

  String _statusText(String wsUrl) {
    if (!_results.containsKey(wsUrl)) return "";
    final result = _results[wsUrl];
    if (result == null) return "测试中…";
    if (result.ok) {
      return "可用 ${result.latencyMs}ms（${result.detail}）";
    }
    return "不可用：${result.detail}";
  }

  Color _statusColor(String wsUrl) {
    if (!_results.containsKey(wsUrl)) {
      return Colors.grey;
    }
    final result = _results[wsUrl];
    if (result == null) return Colors.grey;
    return result.ok ? Colors.green : Colors.red;
  }

  Future<void> _pickCustom() async {
    if (IosPanel.available) {
      final panel = await IosPanel.show(
        title: _customTitle,
        kind: 'form',
        items: [
          {
            'id': 'url',
            'kind': 'text',
            'label': '同步服务地址',
            'value': SignalRService.configuredUrl,
            'placeholder': SignalRService.kDefaultUrl,
            'keyboard': 'url',
          },
        ],
        actions: const [
          {'id': 'save', 'label': '确定'},
        ],
        validate: (values) =>
            _customAddressError(values['url'] as String? ?? ''),
      );
      if (panel.handled) {
        final value = panel.values['url'];
        if (mounted && panel.action == 'save' && value is String) {
          Navigator.of(context).pop(value.trim());
        }
        return;
      }
    }

    final value = await Utils.showEditTextDialog(
      SignalRService.configuredUrl,
      title: _customTitle,
      hintText: SignalRService.kDefaultUrl,
      validate: (text) {
        final error = _customAddressError(text);
        if (error != null) SmartDialog.showToast(error);
        return error == null;
      },
    );
    if (value == null) return;
    if (mounted) Navigator.of(context).pop(value.trim());
  }

  String? _customAddressError(String input) {
    final url = input.trim();
    if (url.isEmpty) return null;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'wss' && uri.scheme != 'ws') ||
        uri.host.isEmpty) {
      return '请输入 ws:// 或 wss:// 开头的同步服务地址';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final configured = SignalRService.configuredUrl;
    final fallback = _buildFallback(configured);
    if (!widget.useNative) return fallback;
    final presets = {
      for (final preset in SignalRService.kServerPresets) preset.wsUrl: preset,
    };
    return IosNativeList(
      title: '选择同步站点',
      dark: Theme.of(context).brightness == Brightness.dark,
      glass: true,
      items: [
        const {'id': 'help', 'kind': 'info', 'label': _probeHelp},
        for (final preset in presets.values)
          {
            'id': preset.wsUrl,
            'label': preset.label,
            'subtitle': '${preset.note}\n${_statusText(preset.wsUrl)}',
            'selected': preset.wsUrl == configured,
          },
        {
          'id': 'custom',
          'label': '自定义地址…',
          'subtitle': _customHint,
          'selected': !presets.containsKey(configured),
        },
      ],
      actions: const [
        {'id': 'cancel', 'label': '取消'},
      ],
      onEvent: (id, event, _) {
        if (event != 'tap') return;
        if (id == 'custom') {
          _pickCustom();
        } else if (id == 'cancel' || presets.containsKey(id)) {
          Navigator.of(context).pop(id == 'cancel' ? null : id);
        }
      },
      fallback: fallback,
    );
  }

  Widget _buildFallback(String configured) => AlertDialog(
        title: const Text("选择同步站点"),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _probeHelp,
                style: Get.textTheme.bodySmall?.copyWith(color: Colors.grey),
              ),
              AppStyle.vGap8,
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final preset in SignalRService.kServerPresets) ...[
                        ListTile(
                          title: Text(preset.label),
                          subtitle: Text(
                            "${preset.note}\n${_statusText(preset.wsUrl)}",
                            style: Get.textTheme.bodySmall,
                          ),
                          isThreeLine: true,
                          trailing: preset.wsUrl == configured
                              ? const Icon(Icons.check)
                              : Icon(
                                  Icons.circle,
                                  size: 12,
                                  color: _statusColor(preset.wsUrl),
                                ),
                          onTap: () => Navigator.of(context).pop(preset.wsUrl),
                        ),
                        AppStyle.divider,
                      ],
                      ListTile(
                        title: const Text("自定义地址…"),
                        subtitle: const Text(_customHint),
                        trailing:
                            SignalRService.presetForUrl(configured) == null
                                ? const Icon(Icons.check)
                                : null,
                        onTap: _pickCustom,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("取消"),
          ),
        ],
      );
}
