import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/platform_utils.dart';
import 'package:simple_live_app/services/iphone_duo_posture_service.dart';

/// Settings can be edited on the cover screen. Starting playback still
/// requires enough space in the current window.
class MultiRoomSettingsVisibility extends StatefulWidget {
  const MultiRoomSettingsVisibility({super.key, required this.builder});

  final Widget Function(BuildContext, bool visible) builder;

  @override
  State<MultiRoomSettingsVisibility> createState() =>
      _MultiRoomSettingsVisibilityState();
}

class _MultiRoomSettingsVisibilityState
    extends State<MultiRoomSettingsVisibility> {
  static const _channel = MethodChannel('simple_live/app_window');
  bool _hasLargePanel = false;
  Future<bool>? _androidPanel;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (defaultTargetPlatform != TargetPlatform.android || _hasLargePanel) {
      return;
    }
    final hasFold = MediaQuery.displayFeaturesOf(context).any((feature) =>
        feature.type == DisplayFeatureType.fold ||
        feature.type == DisplayFeatureType.hinge);
    // supportsInlineMultiRoomOf subscribes to size changes, including folds.
    _androidPanel = _hasLargeAndroidPanel(hasFold);
  }

  Future<bool> _hasLargeAndroidPanel(bool hasFold) async {
    try {
      final side = await _channel.invokeMethod<num>(
        'getFoldableShortSide',
        {'hasFold': hasFold},
      );
      return side != null && side >= PlatformUtils.multiRoomMinShortestSide;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fits = PlatformUtils.supportsInlineMultiRoomOf(context);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return Obx(() {
        final duo = IphoneDuoPostureService.instance.layout.value;
        final largest = duo.largestPanelShortSide;
        // On a cold start with Duo closed, the inner screen may not have been
        // measured yet. API availability alone also matches ordinary iPhones.
        if (largest != null && largest > 0) {
          _hasLargePanel = largest >= PlatformUtils.multiRoomMinShortestSide;
        } else if (duo.isBookMode ||
            duo.hingeAngle != null ||
            duo.hingeStatus != 'unknown') {
          _hasLargePanel = true;
        }
        return Builder(
          builder: (context) => widget.builder(context, fits || _hasLargePanel),
        );
      });
    }
    if (_androidPanel == null) return widget.builder(context, fits);
    return FutureBuilder<bool>(
      future: _androidPanel,
      builder: (context, snapshot) {
        _hasLargePanel |= snapshot.data == true;
        if (!fits &&
            !_hasLargePanel &&
            snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        return widget.builder(context, fits || _hasLargePanel);
      },
    );
  }
}
