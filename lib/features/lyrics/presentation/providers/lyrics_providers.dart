import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/cache/lyrics_offset_store.dart';
import '../../data/providers/lrclib_lyrics_provider.dart';
import '../../data/providers/lyrics_repository.dart';
import '../../data/providers/unison_lyrics_provider.dart';
import '../../data/providers/ytm_official_lyrics_provider.dart';

class LyricsSettingsState {
  const LyricsSettingsState({
    this.showTranslation = true,
    this.showTransliteration = true,
    this.lowPowerMode = false,
    this.offsetMs = 0,
    this.activeTrackKey = '',
  });

  final bool showTranslation;
  final bool showTransliteration;
  final bool lowPowerMode;
  final int offsetMs;
  final String activeTrackKey;

  LyricsSettingsState copyWith({
    bool? showTranslation,
    bool? showTransliteration,
    bool? lowPowerMode,
    int? offsetMs,
    String? activeTrackKey,
  }) {
    return LyricsSettingsState(
      showTranslation: showTranslation ?? this.showTranslation,
      showTransliteration: showTransliteration ?? this.showTransliteration,
      lowPowerMode: lowPowerMode ?? this.lowPowerMode,
      offsetMs: offsetMs ?? this.offsetMs,
      activeTrackKey: activeTrackKey ?? this.activeTrackKey,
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
          activeTrackKey == other.activeTrackKey;

  @override
  int get hashCode => Object.hash(
    showTranslation,
    showTransliteration,
    lowPowerMode,
    offsetMs,
    activeTrackKey,
  );
}

class LyricsSettingsNotifier extends Notifier<LyricsSettingsState> {
  @override
  LyricsSettingsState build() => const LyricsSettingsState();

  void toggleTranslation() {
    state = state.copyWith(showTranslation: !state.showTranslation);
  }

  void toggleTransliteration() {
    state = state.copyWith(showTransliteration: !state.showTransliteration);
  }

  void toggleLowPowerMode() {
    state = state.copyWith(lowPowerMode: !state.lowPowerMode);
  }

  Future<void> loadOffsetForTrack(String trackKey) async {
    final normalized = trackKey.trim();
    state = state.copyWith(activeTrackKey: normalized, offsetMs: 0);
    if (normalized.isEmpty) {
      return;
    }
    final store = ref.read(lyricsOffsetStoreProvider);
    final saved = await store.loadOffsetMs(normalized);
    if (state.activeTrackKey == normalized) {
      state = state.copyWith(offsetMs: saved);
    }
  }

  Future<void> adjustOffsetMs(int deltaMs) async {
    final next = (state.offsetMs + deltaMs).clamp(-10000, 10000);
    state = state.copyWith(offsetMs: next);
    if (state.activeTrackKey.isNotEmpty) {
      await ref
          .read(lyricsOffsetStoreProvider)
          .saveOffsetMs(state.activeTrackKey, next);
    }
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

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 7),
      receiveTimeout: const Duration(seconds: 7),
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});

final lyricsOffsetStoreProvider = Provider<LyricsOffsetStore>((ref) {
  return LyricsOffsetStore();
});

final lyricsRepositoryProvider = Provider<LyricsRepository>((ref) {
  final dio = ref.watch(dioProvider);
  return LyricsRepository(
    providers: [
      UnisonLyricsProvider(dio: dio),
      LrclibLyricsProvider(dio: dio),
      const YtmOfficialLyricsProvider(),
    ],
  );
});

final lyricsSettingsProvider =
    NotifierProvider<LyricsSettingsNotifier, LyricsSettingsState>(
      LyricsSettingsNotifier.new,
    );
