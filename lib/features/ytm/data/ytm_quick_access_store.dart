import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/ytm_models.dart';

/// クイックアクセス（ホーム 3×3）の同一項目識別キーを返す。
String quickAccessTrackKey(YtmTrack track) {
  if (!track.isCollection && track.videoId.isNotEmpty) {
    return 'v:${track.videoId}';
  }
  return 'b:${track.browseId ?? ''}:${track.title}';
}

/// クイックアクセス用のピン止め項目＋「もう一度聴く」補充項目を重複なく合成する。
List<YtmTrack> mergeQuickAccessTracks({
  required List<YtmTrack> pinned,
  required List<YtmTrack> fallbackItems,
  int maxItems = 27,
}) {
  final result = <YtmTrack>[];
  final seen = <String>{};

  for (final item in pinned) {
    final key = quickAccessTrackKey(item);
    if (seen.add(key)) {
      result.add(item);
      if (result.length >= maxItems) {
        return result;
      }
    }
  }

  for (final item in fallbackItems) {
    final key = quickAccessTrackKey(item);
    if (seen.add(key)) {
      result.add(item);
      if (result.length >= maxItems) {
        return result;
      }
    }
  }

  return result;
}

/// アカウント別スコープでクイックアクセス（3×3）のピン止め楽曲を端末ストレージに永続化するストア。
class YtmQuickAccessStore {
  static const String _keyPrefix = 'ytm_quick_access_pins_v1_';
  static const int maxPinnedItems = 9;

  String _storageKey(String scope) => '$_keyPrefix$scope';

  Future<SharedPreferences?> _prefsOrNull() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  Future<List<YtmTrack>> loadPins(String scope) async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return const [];
    final raw = prefs.getString(_storageKey(scope));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final pins = <YtmTrack>[];
      final seen = <String>{};
      for (final entry in decoded) {
        if (entry is Map) {
          final track = YtmTrack.fromJson(Map<String, dynamic>.from(entry));
          if (track.title.isEmpty) continue;
          final key = quickAccessTrackKey(track);
          if (seen.add(key)) {
            pins.add(track);
            if (pins.length >= maxPinnedItems) break;
          }
        }
      }
      return pins;
    } catch (_) {
      return const [];
    }
  }

  Future<void> savePins(String scope, List<YtmTrack> tracks) async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return;
    final capped = tracks.take(maxPinnedItems).toList(growable: false);
    final payload = jsonEncode([for (final t in capped) t.toJson()]);
    await prefs.setString(_storageKey(scope), payload);
  }

  Future<void> clearScope(String scope) async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return;
    await prefs.remove(_storageKey(scope));
  }
}
