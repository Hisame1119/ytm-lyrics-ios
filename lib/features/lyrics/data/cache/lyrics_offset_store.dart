import 'package:shared_preferences/shared_preferences.dart';

/// 曲単位（`videoId` または `artist::title`）のタイミングオフセット (ms) を永続化するストア。
class LyricsOffsetStore {
  LyricsOffsetStore({Future<SharedPreferences>? prefsFuture})
    : _prefsFuture = prefsFuture ?? SharedPreferences.getInstance();

  static const String _keyPrefix = 'lyrics_offset_ms::';

  final Future<SharedPreferences> _prefsFuture;

  Future<int> loadOffsetMs(String trackKey) async {
    final normalized = trackKey.trim();
    if (normalized.isEmpty) {
      return 0;
    }
    final prefs = await _prefsFuture;
    return prefs.getInt('$_keyPrefix$normalized') ?? 0;
  }

  Future<void> saveOffsetMs(String trackKey, int offsetMs) async {
    final normalized = trackKey.trim();
    if (normalized.isEmpty) {
      return;
    }
    final prefs = await _prefsFuture;
    if (offsetMs == 0) {
      await prefs.remove('$_keyPrefix$normalized');
    } else {
      await prefs.setInt('$_keyPrefix$normalized', offsetMs);
    }
  }

  Future<void> resetOffsetMs(String trackKey) => saveOffsetMs(trackKey, 0);
}
