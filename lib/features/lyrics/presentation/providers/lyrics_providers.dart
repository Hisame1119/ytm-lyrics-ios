import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../app/dio_provider.dart';
import '../../../translation/data/lyrics_translation_service.dart';
import '../../../translation/domain/translation_models.dart';
import '../../../ytm/presentation/providers/ytm_providers.dart';
import '../../data/cache/lyrics_cache_store.dart';
import '../../data/cache/lyrics_offset_store.dart';
import '../../data/providers/kugou_lyrics_provider.dart';
import '../../data/providers/lrchub_lyrics_provider.dart';
import '../../data/providers/lrclib_lyrics_provider.dart';
import '../../data/providers/lyrics_plus_ttml_provider.dart';
import '../../data/providers/lyrics_repository.dart';
import '../../data/providers/netease_lyrics_provider.dart';
import '../../data/providers/unison_lyrics_provider.dart';
import '../../data/providers/ytm_official_lyrics_provider.dart';
import 'unison_community_provider.dart';

export '../../../../app/dio_provider.dart';

class LyricsSettingsState {
  const LyricsSettingsState({
    this.showTranslation = true,
    this.showTransliteration = true,
    this.lowPowerMode = false,
    this.offsetMs = 0,
    this.activeTrackKey = '',
    this.targetLanguage = TranslationTargetLanguage.ja,
    this.autoTransliterate = true,
    this.showPerformanceOverlay = false,
    this.landscapeLayout,
    this.prefsLoaded = false,
  });

  final bool showTranslation;
  final bool showTransliteration;
  final bool lowPowerMode;
  final int offsetMs;
  final String activeTrackKey;
  final TranslationTargetLanguage targetLanguage;
  final bool autoTransliterate;
  final bool showPerformanceOverlay;

  /// 横画面レイアウトの保存値。`null` は端末の初期値に従う。
  final bool? landscapeLayout;

  /// 保存値の読み込みが済んだかどうか。向きの固定はこれが true になってから行う。
  final bool prefsLoaded;

  static const Object _unset = Object();

  LyricsSettingsState copyWith({
    bool? showTranslation,
    bool? showTransliteration,
    bool? lowPowerMode,
    int? offsetMs,
    String? activeTrackKey,
    TranslationTargetLanguage? targetLanguage,
    bool? autoTransliterate,
    bool? showPerformanceOverlay,
    Object? landscapeLayout = _unset,
    bool? prefsLoaded,
  }) {
    return LyricsSettingsState(
      showTranslation: showTranslation ?? this.showTranslation,
      showTransliteration: showTransliteration ?? this.showTransliteration,
      lowPowerMode: lowPowerMode ?? this.lowPowerMode,
      offsetMs: offsetMs ?? this.offsetMs,
      activeTrackKey: activeTrackKey ?? this.activeTrackKey,
      targetLanguage: targetLanguage ?? this.targetLanguage,
      autoTransliterate: autoTransliterate ?? this.autoTransliterate,
      showPerformanceOverlay:
          showPerformanceOverlay ?? this.showPerformanceOverlay,
      landscapeLayout: identical(landscapeLayout, _unset)
          ? this.landscapeLayout
          : landscapeLayout as bool?,
      prefsLoaded: prefsLoaded ?? this.prefsLoaded,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsSettingsState &&
          runtimeType == other.runtimeType &&
          showTranslation == other.showTranslation &&
          showTransliteration == other.showTransliteration &&
          lowPowerMode == other.lowPowerMode &&
          offsetMs == other.offsetMs &&
          activeTrackKey == other.activeTrackKey &&
          targetLanguage == other.targetLanguage &&
          autoTransliterate == other.autoTransliterate &&
          showPerformanceOverlay == other.showPerformanceOverlay &&
          landscapeLayout == other.landscapeLayout &&
          prefsLoaded == other.prefsLoaded;

  @override
  int get hashCode => Object.hash(
    showTranslation,
    showTransliteration,
    lowPowerMode,
    offsetMs,
    activeTrackKey,
    targetLanguage,
    autoTransliterate,
    showPerformanceOverlay,
    landscapeLayout,
    prefsLoaded,
  );
}

class LyricsSettingsNotifier extends Notifier<LyricsSettingsState> {
  static const String _showTranslationKey = 'lyrics_pref_show_translation_v1';
  static const String _showTranslitKey = 'lyrics_pref_show_translit_v1';
  static const String _lowPowerKey = 'lyrics_pref_low_power_v1';
  static const String _targetLangKey = 'lyrics_pref_target_lang_v1';
  static const String _autoTranslitKey = 'lyrics_pref_auto_translit_v1';
  static const String _perfOverlayKey = 'lyrics_pref_perf_overlay_v1';
  static const String _landscapeLayoutKey = 'lyrics_pref_landscape_layout_v1';

  @override
  LyricsSettingsState build() {
    unawaited(_loadPrefs());
    return const LyricsSettingsState();
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      state = state.copyWith(
        showTranslation:
            prefs.getBool(_showTranslationKey) ?? state.showTranslation,
        showTransliteration:
            prefs.getBool(_showTranslitKey) ?? state.showTransliteration,
        lowPowerMode: prefs.getBool(_lowPowerKey) ?? state.lowPowerMode,
        targetLanguage: prefs.getString(_targetLangKey) != null
            ? TranslationTargetLanguage.fromCode(
                prefs.getString(_targetLangKey),
              )
            : state.targetLanguage,
        autoTransliterate:
            prefs.getBool(_autoTranslitKey) ?? state.autoTransliterate,
        showPerformanceOverlay:
            prefs.getBool(_perfOverlayKey) ?? state.showPerformanceOverlay,
        // 読み込み前に切り替えられていたら、その値を優先する
        landscapeLayout:
            state.landscapeLayout ?? prefs.getBool(_landscapeLayoutKey),
        prefsLoaded: true,
      );
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(prefsLoaded: true);
      }
    }
  }

  Future<void> _saveBool(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  void toggleTranslation() {
    final next = !state.showTranslation;
    state = state.copyWith(showTranslation: next);
    unawaited(_saveBool(_showTranslationKey, next));
  }

  void toggleTransliteration() {
    final next = !state.showTransliteration;
    state = state.copyWith(showTransliteration: next);
    unawaited(_saveBool(_showTranslitKey, next));
  }

  void toggleLowPowerMode() {
    final next = !state.lowPowerMode;
    state = state.copyWith(lowPowerMode: next);
    unawaited(_saveBool(_lowPowerKey, next));
  }

  Future<void> setTargetLanguage(TranslationTargetLanguage language) async {
    if (state.targetLanguage == language) return;
    state = state.copyWith(targetLanguage: language);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_targetLangKey, language.code);
    } catch (_) {}
  }

  void toggleAutoTransliterate() {
    final next = !state.autoTransliterate;
    state = state.copyWith(autoTransliterate: next);
    unawaited(_saveBool(_autoTranslitKey, next));
  }

  void togglePerformanceOverlay() {
    final next = !state.showPerformanceOverlay;
    state = state.copyWith(showPerformanceOverlay: next);
    unawaited(_saveBool(_perfOverlayKey, next));
  }

  void setLandscapeLayout(bool value) {
    if (state.landscapeLayout == value) return;
    state = state.copyWith(landscapeLayout: value);
    unawaited(_saveBool(_landscapeLayoutKey, value));
  }

  Future<void> loadOffsetForTrack(String trackKey) async {
    final normalized = trackKey.trim();
    state = state.copyWith(activeTrackKey: normalized, offsetMs: 0);
    if (normalized.isEmpty) {
      return;
    }
    final store = ref.read(lyricsOffsetStoreProvider);
    final saved = await store.loadOffsetMs(normalized);
    if (ref.mounted && state.activeTrackKey == normalized) {
      state = state.copyWith(offsetMs: saved);
    }
  }

  Future<void> adjustOffsetMs(int deltaMs) async {
    final next = (state.offsetMs + deltaMs).clamp(-10000, 10000);
    await setOffsetMs(next);
  }

  Future<void> setOffsetMs(int offsetMs) async {
    final clamped = offsetMs.clamp(-10000, 10000);
    state = state.copyWith(offsetMs: clamped);
    if (state.activeTrackKey.isNotEmpty) {
      await ref
          .read(lyricsOffsetStoreProvider)
          .saveOffsetMs(state.activeTrackKey, clamped);
    }
  }

  Future<void> resetOffsetMs() => setOffsetMs(0);
}

final lyricsOffsetStoreProvider = Provider<LyricsOffsetStore>((ref) {
  return LyricsOffsetStore();
});

final lyricsCacheStoreProvider = Provider<LyricsCacheStore>((ref) {
  return LyricsCacheStore();
});

final lyricsTranslationServiceProvider = Provider<LyricsTranslationService>((
  ref,
) {
  return LyricsTranslationService(dio: ref.watch(dioProvider));
});

final lyricsRepositoryProvider = Provider<LyricsRepository>((ref) {
  final dio = ref.watch(dioProvider);
  final ytmClient = ref.watch(ytmInnerTubeClientProvider);
  final cacheStore = ref.watch(lyricsCacheStoreProvider);
  final unisonIdentity = ref.watch(unisonIdentityManagerProvider);
  return LyricsRepository(
    persistentCache: cacheStore,
    providers: [
      UnisonLyricsProvider(
        dio: dio,
        keyIdResolver: unisonIdentity.getStoredKeyId,
      ),
      LyricsPlusTtmlProvider(dio: dio),
      LrchubLyricsProvider(dio: dio),
      LrclibLyricsProvider(dio: dio),
      NeteaseLyricsProvider(dio: dio),
      KugouLyricsProvider(dio: dio),
      YtmOfficialLyricsProvider(client: ytmClient),
    ],
  );
});

final lyricsSettingsProvider =
    NotifierProvider<LyricsSettingsNotifier, LyricsSettingsState>(
      LyricsSettingsNotifier.new,
    );
