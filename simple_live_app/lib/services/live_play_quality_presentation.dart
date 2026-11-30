import 'package:simple_live_core/simple_live_core.dart';

/// Keeps the quality requested by the user separate from the quality reported
/// by the provider or playback backend.
class LivePlayQualityPresentation {
  factory LivePlayQualityPresentation({
    required String requestedQuality,
    required LivePlayQuality? actualQuality,
  }) {
    final requested = requestedQuality.trim();
    final actualName = actualQuality?.quality.trim();
    return LivePlayQualityPresentation._(
      requestedQuality: requested,
      actualQuality: actualQuality,
      actualQualityName: actualName?.isNotEmpty == true ? actualName : null,
      displayQuality: actualName?.isNotEmpty == true ? actualName! : requested,
    );
  }

  const LivePlayQualityPresentation._({
    required this.requestedQuality,
    required this.actualQuality,
    required this.actualQualityName,
    required this.displayQuality,
  });

  final String requestedQuality;
  final LivePlayQuality? actualQuality;
  final String? actualQualityName;
  final String displayQuality;

  bool get isMismatch =>
      actualQualityName != null && actualQualityName != requestedQuality;

  String? get comparisonLabel {
    final actual = actualQualityName;
    if (actual == null || requestedQuality.isEmpty) return null;
    return '请求：$requestedQuality · 实际：$actual';
  }

  String? get mismatchNotice {
    if (!isMismatch) return null;
    final actual = actualQualityName!;
    if (actual == '清晰度未确认') {
      return '请求$requestedQuality，实际清晰度未确认';
    }
    return '请求$requestedQuality，实际为$actual';
  }
}

class LivePlayQualityMismatchTracker {
  String? _lastMismatchNotice;

  String? update(LivePlayQualityPresentation presentation) {
    final notice = presentation.mismatchNotice;
    if (notice == null) {
      reset();
      return null;
    }
    if (notice == _lastMismatchNotice) return null;
    _lastMismatchNotice = notice;
    return notice;
  }

  void reset() {
    _lastMismatchNotice = null;
  }
}

bool isCurrentMultiRoomQualityOperation({
  required int operationRevision,
  required int currentOperationRevision,
  required bool operationCancelled,
}) {
  return !operationCancelled && operationRevision == currentOperationRevision;
}

int? resolveMultiRoomQualityIndex({
  required LivePlayQuality requestedQuality,
  required int requestedIndex,
  required List<LivePlayQuality> availableQualities,
}) {
  if (availableQualities.isEmpty) return null;
  if (requestedIndex >= 0 &&
      requestedIndex < availableQualities.length &&
      availableQualities[requestedIndex].quality == requestedQuality.quality) {
    return requestedIndex;
  }
  final matchingIndex = availableQualities.indexWhere(
    (quality) => quality.quality == requestedQuality.quality,
  );
  if (matchingIndex >= 0) return matchingIndex;
  return requestedIndex.clamp(0, availableQualities.length - 1).toInt();
}

