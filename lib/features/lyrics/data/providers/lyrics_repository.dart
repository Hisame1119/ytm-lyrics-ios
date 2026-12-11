import 'dart:async';

import 'package:dio/dio.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';
import '../cache/lyrics_cache_store.dart';

/// リポジトリ取得結果（採用ドキュメントと試行プロバイダ履歴）。
class LyricsFetchOutcome {
  const LyricsFetchOutcome({
    required this.document,
    required this.attemptedProviders,
    this.fromCache = false,
  });

  final LyricsDocument document;
  final List<String> attemptedProviders;
  final bool fromCache;
}

/// 優先順（Unison → LyricsPlus → LRCHub2 → LRCLIB → NetEase → KuGou → YTM 公式）に従い
/// フォールバックとインメモリ／永続キャッシュを制御する歌詞リポジトリ。
class LyricsRepository {
  LyricsRepository({
    required List<LyricsProvider> providers,
    this._persistentCache,
    this.hitCacheTtl = const Duration(days: 7),
    this.missCacheTtl = const Duration(minutes: 15),
    DateTime Function()? clock,
  }) : _providers = List.unmodifiable(providers),
       _clock = clock ?? DateTime.now;

  final List<LyricsProvider> _providers;
  final LyricsCacheStore? _persistentCache;
  final Duration hitCacheTtl;
  final Duration missCacheTtl;
  final DateTime Function() _clock;

  final Map<String, _CacheEntry> _cache = {};

  Future<LyricsFetchOutcome> getLyrics(
    LyricsQuery query, {
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async {
    final cacheKey = query.storageKey;
    final now = _clock();

    if (!forceRefresh) {
      final cached = _cache[cacheKey];
      if (cached != null &&
          now.isBefore(cached.expiresAt) &&
          !_isStaleUnisonDocument(cached.outcome.document)) {
        return LyricsFetchOutcome(
          document: cached.outcome.document,
          attemptedProviders: cached.outcome.attemptedProviders,
          fromCache: true,
        );
      }

      final persisted = await _persistentCache?.load(cacheKey, now: now);
      if (persisted != null &&
          !_isStaleUnisonDocument(persisted.outcome.document)) {
        _cache[cacheKey] = _CacheEntry(
          outcome: persisted.outcome,
          expiresAt: persisted.expiresAt,
        );
        return persisted.outcome;
      }
    }

    final attempted = <String>[];
    LyricsDocument? bestDoc;

    for (final provider in _providers) {
      if (cancelToken?.isCancelled == true) {
        break;
      }
      attempted.add(provider.displayName);

      final candidate = await provider.fetchLyrics(
        query,
        cancelToken: cancelToken,
      );
      if (candidate == null) {
        continue;
      }

      final allowTranslationTieBreak =
          candidate.source != LyricsProviderType.netease &&
          candidate.source != LyricsProviderType.kugou;
      final preferCandidate =
          bestDoc == null ||
          candidate.syncLevel.priority > bestDoc.syncLevel.priority ||
          (candidate.syncLevel.priority == bestDoc.syncLevel.priority &&
              allowTranslationTieBreak &&
              candidate.hasEmbeddedTranslations &&
              !bestDoc.hasEmbeddedTranslations);
      if (preferCandidate) {
        bestDoc = candidate;
      }

      // 単語・音節同期（最高精度）が得られたら下位プロバイダへ進まず確定
      if (bestDoc.syncLevel == LyricsSyncLevel.syllable) {
        break;
      }
    }

    final finalDoc =
        bestDoc ??
        LyricsDocument(
          videoId: query.videoId,
          title: query.title,
          artist: query.artist,
          album: query.album,
          syncLevel: LyricsSyncLevel.none,
          lines: const [],
          source: LyricsProviderType.ytmOfficial,
        );

    final outcome = LyricsFetchOutcome(
      document: finalDoc,
      attemptedProviders: List.unmodifiable(attempted),
    );

    final ttl = finalDoc.syncLevel == LyricsSyncLevel.none
        ? missCacheTtl
        : hitCacheTtl;
    final expiresAt = now.add(ttl);
    _cache[cacheKey] = _CacheEntry(outcome: outcome, expiresAt: expiresAt);
    await _persistentCache?.save(cacheKey, outcome, expiresAt);

    return outcome;
  }

  /// 投票機能の追加前に保存された Unison ドキュメントは `unisonLyricsId` を
  /// 欠いたままキャッシュされ、投票ボタンが表示されなくなる。ID を欠く
  /// Unison ドキュメントはキャッシュミスとして扱い、再取得で回復させる。
  bool _isStaleUnisonDocument(LyricsDocument document) {
    return document.source == LyricsProviderType.unison &&
        document.attribution?.unisonLyricsId == null;
  }

  void clearCache() {
    _cache.clear();
    final persistent = _persistentCache;
    if (persistent != null) {
      unawaited(persistent.clearAll());
    }
  }

  Future<void> clearAllCaches() async {
    _cache.clear();
    await _persistentCache?.clearAll();
  }
}

class _CacheEntry {
  const _CacheEntry({required this.outcome, required this.expiresAt});

  final LyricsFetchOutcome outcome;
  final DateTime expiresAt;
}
