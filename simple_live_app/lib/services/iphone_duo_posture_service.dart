import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

enum IphoneDuoLayoutKind {
  singlePane,
  verticalBook,
  horizontalSplit,
  unknown,
}

class IphoneDuoLayoutState {
  const IphoneDuoLayoutState({
    required this.kind,
    this.posture = 'unknown',
    this.divisionAxis = 'none',
    this.divisionFrame,
    this.primaryPane,
    this.secondaryPane,
    this.hingeAngle,
    this.largestPanelShortSide,
    this.hingeStatus = 'unknown',
    this.supported = false,
  });

  const IphoneDuoLayoutState.unknown()
      : this(kind: IphoneDuoLayoutKind.unknown);

  final IphoneDuoLayoutKind kind;
  final String posture;
  final String divisionAxis;
  final Rect? divisionFrame;
  final Rect? primaryPane;
  final Rect? secondaryPane;
  final double? hingeAngle;
  final double? largestPanelShortSide;
  final String hingeStatus;
  final bool supported;

  bool get isBookMode =>
      kind == IphoneDuoLayoutKind.verticalBook ||
      kind == IphoneDuoLayoutKind.horizontalSplit;

  bool get isVerticalBookMode => kind == IphoneDuoLayoutKind.verticalBook;

  bool get isHorizontalBookMode => kind == IphoneDuoLayoutKind.horizontalSplit;

  static IphoneDuoLayoutState fromMap(Map<Object?, Object?> raw) {
    final kind = _parseKind(raw['layoutKind']);
    return IphoneDuoLayoutState(
      kind: kind,
      posture: raw['posture']?.toString() ?? 'unknown',
      divisionAxis: raw['divisionAxis']?.toString() ?? 'none',
      divisionFrame: _parseRect(raw['divisionFrame']),
      primaryPane: _parseRect(raw['primaryPane']),
      secondaryPane: _parseRect(raw['secondaryPane']),
      hingeAngle: _parseDouble(raw['hingeAngle']),
      largestPanelShortSide: _parseDouble(raw['largestPanelShortSide']),
      hingeStatus: raw['hingeStatus']?.toString() ?? 'unknown',
      supported: raw['supported'] == true,
    );
  }

  Map<String, Object?> toMap() => {
        'layoutKind': kind.name,
        'posture': posture,
        'divisionAxis': divisionAxis,
        'divisionFrame': _rectToList(divisionFrame),
        'primaryPane': _rectToList(primaryPane),
        'secondaryPane': _rectToList(secondaryPane),
        'hingeAngle': hingeAngle,
        if (largestPanelShortSide != null)
          'largestPanelShortSide': largestPanelShortSide,
        'hingeStatus': hingeStatus,
        'supported': supported,
      };

  @override
  String toString() => 'IphoneDuoLayoutState(${toMap()})';

  static IphoneDuoLayoutKind _parseKind(Object? value) {
    final normalized = value?.toString().trim();
    return IphoneDuoLayoutKind.values.firstWhere(
      (kind) => kind.name == normalized,
      orElse: () => IphoneDuoLayoutKind.unknown,
    );
  }

  static Rect? _parseRect(Object? value) {
    if (value is! List || value.length < 4) {
      return null;
    }
    final left = _parseDouble(value[0]);
    final top = _parseDouble(value[1]);
    final width = _parseDouble(value[2]);
    final height = _parseDouble(value[3]);
    if (left == null || top == null || width == null || height == null) {
      return null;
    }
    return Rect.fromLTWH(left, top, width, height);
  }

  static List<double>? _rectToList(Rect? rect) {
    if (rect == null) {
      return null;
    }
    return [rect.left, rect.top, rect.width, rect.height];
  }

  static double? _parseDouble(Object? value) {
    if (value is num && value.isFinite) {
      return value.toDouble();
    }
    final parsed = double.tryParse(value?.toString() ?? '');
    return parsed?.isFinite == true ? parsed : null;
  }
}

class IphoneDuoPostureService with WidgetsBindingObserver {
  IphoneDuoPostureService({
    MethodChannel? channel,
    EventChannel? eventChannel,
    bool Function()? isIOS,
  })  : _channel = channel ?? const MethodChannel(_channelName),
        _eventChannel = eventChannel ?? const EventChannel(_eventChannelName),
        _isIOS = isIOS ?? (() => Platform.isIOS);

  static const _channelName = 'simple_live/iphone_duo_posture';
  static const _eventChannelName = 'simple_live/iphone_duo_posture_events';

  static final IphoneDuoPostureService instance = IphoneDuoPostureService();

  final MethodChannel _channel;
  final EventChannel _eventChannel;
  final bool Function() _isIOS;
  final Rx<IphoneDuoLayoutState> layout =
      const IphoneDuoLayoutState.unknown().obs;

  StreamSubscription<Object?>? _events;
  bool _initialized = false;
  Future<void>? _refreshFuture;

  Future<void> initialize() async {
    if (_initialized || !_isIOS()) {
      return;
    }
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _events = _eventChannel.receiveBroadcastStream().listen(
          _applyEvent,
          onError: (_, __) {},
        );
    await refresh();
  }

  Future<void> refresh() {
    if (!_isIOS()) {
      return Future<void>.value();
    }
    final existing = _refreshFuture;
    if (existing != null) {
      return existing;
    }
    final future = _refreshInternal();
    _refreshFuture = future;
    return future.whenComplete(() {
      if (identical(_refreshFuture, future)) {
        _refreshFuture = null;
      }
    });
  }

  Future<void> _refreshInternal() async {
    try {
      final result = await _channel.invokeMethod<Object?>('getState');
      if (result is Map) {
        _applyEvent(Map<Object?, Object?>.from(result));
      }
    } on MissingPluginException {
      layout.value = const IphoneDuoLayoutState.unknown();
    } on PlatformException catch (error) {
      debugPrint('iPhone Duo posture bridge failed: $error');
      layout.value = const IphoneDuoLayoutState.unknown();
    }
  }

  void _applyEvent(Object? value) {
    if (value is Map) {
      layout.value = IphoneDuoLayoutState.fromMap(
        Map<Object?, Object?>.from(value),
      );
    }
  }

  @override
  void didChangeMetrics() {
    unawaited(refresh());
  }

  Future<void> dispose() async {
    if (_initialized) {
      WidgetsBinding.instance.removeObserver(this);
      _initialized = false;
    }
    await _events?.cancel();
    _events = null;
  }
}
