import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'live_stream_protocol.dart';

bool isBilibiliMcdn(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  return uri.host.contains('mcdn') ||
      (uri.queryParameters['cdn']?.toLowerCase().contains('mcdn') ?? false);
}

/// Compare the actual signed streams within one protocol tier. A TCP
/// handshake alone can also succeed on an expired URL or a stalled CDN.
Future<int> findFastestBilibiliLine(
  List<String> urls, {
  required Map<String, String>? headers,
  Duration totalBudget = const Duration(milliseconds: 1800),
}) async {
  final indices = lowestLatencyLineIndices(urls);
  if (indices.isEmpty) return 0;
  final seen = <String>{};
  final primary = <int>[];
  final backup = <int>[];
  for (final index in indices) {
    final url = urls[index];
    if (!seen.add(url)) continue;
    (isBilibiliMcdn(url) ? backup : primary).add(index);
  }
  // Limit simultaneous stream downloads, especially in multi-room playback.
  final candidates = [...primary, ...backup];
  final initial = candidates.first;
  if (candidates.length == 1) return initial;

  final client = HttpClient()..connectionTimeout = totalBudget;
  final done = Completer<void>();
  Timer? grace;
  int? best;
  int? bestBackup;
  var next = 0;
  void finish() {
    if (!done.isCompleted) done.complete();
  }

  Future<bool> probe(int index) async {
    try {
      final url = urls[index];
      final request = await client.getUrl(Uri.parse(url));
      headers?.forEach(request.headers.set);
      final response = await request.close();
      return await _hasStreamData(response, classifyLiveStreamProtocol(url));
    } on Exception {
      // A failed request or cancellation only disqualifies this line.
      return false;
    }
  }

  Future<void> worker() async {
    while (!done.isCompleted && best == null && next < candidates.length) {
      final index = candidates[next++];
      if (!await probe(index)) continue;
      if (done.isCompleted) return;
      if (primary.isNotEmpty && backup.contains(index)) {
        bestBackup ??= index;
        return;
      }
      // Avoid reopening the player for a small difference in startup time.
      if (index == initial) {
        best = initial;
        finish();
      } else {
        best ??= index;
        grace ??= Timer(const Duration(milliseconds: 150), finish);
      }
    }
  }

  try {
    final workers = Future.wait(candidates.take(4).map((_) => worker()));
    await Future.any<void>([workers, done.future])
        .timeout(totalBudget, onTimeout: finish);
    return best ?? bestBackup ?? initial;
  } finally {
    finish();
    grace?.cancel();
    client.close(force: true);
  }
}

Future<bool> _hasStreamData(
  HttpClientResponse response,
  LiveStreamProtocol protocol,
) async {
  if (response.statusCode != HttpStatus.ok &&
      response.statusCode != HttpStatus.partialContent) {
    return false;
  }
  if (protocol == LiveStreamProtocol.hls) {
    // Require at least one segment or variant URI after the playlist header.
    var first = true;
    var bytes = 0;
    final sample =
        response.takeWhile((chunk) => (bytes += chunk.length) <= 64 * 1024);
    await for (final line
        in sample.transform(utf8.decoder).transform(const LineSplitter())) {
      if (first) {
        if (line.trim() != '#EXTM3U') return false;
        first = false;
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        return true;
      }
    }
    return false;
  }
  final signature = 'FLV'.codeUnits;
  var received = 0;
  await for (final chunk in response) {
    for (var i = 0; i < chunk.length && received + i < signature.length; i++) {
      if (chunk[i] != signature[received + i]) return false;
    }
    received += chunk.length;
    if (received >= 16 * 1024) return true;
  }
  return false;
}
