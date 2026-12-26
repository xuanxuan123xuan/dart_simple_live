import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/services/mpv_options_service.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';

class OtherSettingsController extends BaseController {
  // Keep manual mpv.conf parsing independent of the curated picker choices.
  static Map<String, String> _choices(Map<String, String> entries) {
    final platform = defaultTargetPlatform.name.toLowerCase();
    return {
      for (final entry in entries.entries)
        if (MpvOptionsService.isValueSupportedOn(entry.key, platform))
          entry.key: entry.value,
    };
  }

  // Only the Android video controller accepts an explicit vo.
  final videoOutputDrivers = _choices(const {
    "gpu": "gpu",
    "gpu-next": "gpu-next",
    "sdl": "sdl",
    "null": "null",
    "libmpv": "libmpv",
    "mediacodec_embed": "mediacodec_embed",
  });

  final audioOutputDrivers = _choices({
    "null": "null（无音频输出）",
    "pulse": "pulse",
    "pipewire": "pipewire",
    "alsa": "alsa",
    "oss": "oss",
    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS)
      "jack": "jack",
    if (defaultTargetPlatform == TargetPlatform.windows) ...{
      "directsound": "directsound",
      "winmm": "winmm",
    },
    "wasapi": "wasapi",
    if (defaultTargetPlatform == TargetPlatform.iOS) "audiounit": "audiounit",
    "coreaudio": "coreaudio",
    "opensles": "opensles",
    "audiotrack": "audiotrack",
    if (defaultTargetPlatform == TargetPlatform.android) "aaudio": "aaudio",
    "pcm": "pcm",
    "sdl": "sdl",
    "openal": "openal",
    "libao": "libao",
  });

  final hardwareDecoder = _choices({
    "no": "no",
    "auto": "auto",
    "auto-safe": "auto-safe",
    "yes": "yes",
    "auto-copy": "auto-copy",
    "d3d11va": "d3d11va",
    "d3d11va-copy": "d3d11va-copy",
    "videotoolbox": "videotoolbox",
    "videotoolbox-copy": "videotoolbox-copy",
    "vaapi": "vaapi",
    "vaapi-copy": "vaapi-copy",
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux) ...{
      "nvdec": "nvdec",
      "nvdec-copy": "nvdec-copy",
      "cuda": "cuda",
      "cuda-copy": "cuda-copy",
      "crystalhd": "crystalhd",
    },
    if (defaultTargetPlatform == TargetPlatform.linux) ...{
      "drm": "drm",
      "drm-copy": "drm-copy",
      "rkmpp": "rkmpp",
    },
    if (defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS) ...{
      "vulkan": "vulkan",
      "vulkan-copy": "vulkan-copy",
    },
    "dxva2": "dxva2",
    "dxva2-copy": "dxva2-copy",
    "vdpau": "vdpau",
    "vdpau-copy": "vdpau-copy",
    "mediacodec": "mediacodec",
    "mediacodec-copy": "mediacodec-copy",
  });

  Future<void> editMpvAdvancedOptions() async {
    final native = await IosPanel.show(
      title: '高级 mpv options',
      kind: 'form',
      items: [
        {
          'id': 'options',
          'label': 'options',
          'kind': 'text',
          'value': AppSettingsController.instance.mpvAdvancedOptions.value,
          'placeholder': '每行一个，例如 scale=spline36',
          'multiline': true,
        },
      ],
      actions: [
        {'id': 'save', 'label': '确定'},
      ],
    );
    if (native.handled) {
      if (native.action == 'save') {
        AppSettingsController.instance.setMpvAdvancedOptions(
          native.values['options'] as String? ?? '',
        );
        SmartDialog.showToast('已保存，重开直播间后生效');
        update();
      }
      return;
    }
    final textController = TextEditingController(
      text: AppSettingsController.instance.mpvAdvancedOptions.value,
    );
    final value = await Utils.showDialogSafe<String>(
      context: Get.context!,
      builder: (_) => AlertDialog(
        title: const Text("高级 mpv options"),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: textController,
            minLines: 8,
            maxLines: 14,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: "每行一个，例如 scale=spline36",
            ),
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(onPressed: Get.back, child: const Text("取消")),
          TextButton(
            onPressed: () => Get.back(result: textController.text),
            child: const Text("确定"),
          ),
        ],
      ),
    );
    textController.dispose();
    if (value == null) return;
    AppSettingsController.instance.setMpvAdvancedOptions(value);
    SmartDialog.showToast("已保存，重开直播间后生效");
    update();
  }

  Future<void> importMpvConf() async {
    final path = await MpvOptionsService.importMpvConf();
    if (path == null) return;
    AppSettingsController.instance.setImportedMpvConfPath(path);
    SmartDialog.showToast("已导入 mpv.conf，重开直播间后生效");
    update();
  }

  void clearImportedMpvConf() {
    AppSettingsController.instance.setImportedMpvConfPath("");
    SmartDialog.showToast("已清除导入配置");
    update();
  }
}
