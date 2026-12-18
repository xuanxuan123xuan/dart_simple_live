import 'ohos_playback_signal_adapter.dart';

/// One pass over distinct streams, then one final open with fresh URLs.
/// A refreshed list can be reordered, so it must not reset the retry budget.
class OhosBiliStartup {
  final _failed = <String>{};
  bool _refreshed = false;

  ({int? line, bool refresh})? afterFailure(List<String> urls, int current) {
    if (_refreshed || current < 0 || current >= urls.length) return null;
    _failed.add(fingerprintOhosPlaybackSource(urls[current]));
    for (var i = 0; i < urls.length; i++) {
      if (!_failed.contains(fingerprintOhosPlaybackSource(urls[i]))) {
        return (line: i, refresh: false);
      }
    }
    _refreshed = true;
    return (line: null, refresh: true);
  }
}

/// Keep only a fingerprint, never a signed URL. A hit selects an entry
/// from the current response, even if its query or list position changed.
class OhosBiliRecentLines {
  static const lifetime = Duration(minutes: 15);
  final _entries = <(String, String), ({String id, DateTime expires})>{};

  void remember((String, String) key, String url, DateTime now) {
    final id = fingerprintOhosPlaybackSource(url);
    if (id.isEmpty) return;
    _entries.remove(key);
    if (_entries.length >= 64) _entries.remove(_entries.keys.first);
    _entries[key] = (id: id, expires: now.add(lifetime));
  }

  int? find((String, String) key, List<String> urls, DateTime now) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (!now.isBefore(entry.expires)) {
      _entries.remove(key);
      return null;
    }
    final index = urls.indexWhere(
      (url) => fingerprintOhosPlaybackSource(url) == entry.id,
    );
    return index < 0 ? null : index;
  }

  void forgetFailed((String, String) key, String url) {
    if (_entries[key]?.id == fingerprintOhosPlaybackSource(url)) {
      _entries.remove(key);
    }
  }
}
