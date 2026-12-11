import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 再生・ダウンロードの音質設定。
enum AudioQuality {
  /// Premium 高音質（認証済み WEB_REMIX 経路）。初期値。
  high,

  /// 通常音質（匿名経路のみ）。
  normal,
}

/// 音質設定の永続化プロバイダ。初期値は高音質。
class AudioQualityNotifier extends Notifier<AudioQuality> {
  static const String _key = 'audio_quality_v1';

  /// ユーザーが明示的に切り替えたか。初期読み込みが後から
  /// 上書きしないようにする。
  bool _userChanged = false;

  @override
  AudioQuality build() {
    unawaited(_loadPrefs());
    return AudioQuality.high;
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      if (_userChanged) return;
      final saved = prefs.getString(_key);
      if (saved == AudioQuality.normal.name) {
        state = AudioQuality.normal;
      } else if (saved == AudioQuality.high.name) {
        state = AudioQuality.high;
      }
    } catch (_) {}
  }

  Future<void> setQuality(AudioQuality quality) async {
    _userChanged = true;
    if (state == quality) return;
    state = quality;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, quality.name);
    } catch (_) {}
  }
}

final audioQualityProvider =
    NotifierProvider<AudioQualityNotifier, AudioQuality>(
      AudioQualityNotifier.new,
    );
