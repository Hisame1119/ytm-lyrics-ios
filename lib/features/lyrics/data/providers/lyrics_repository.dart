import 'package:dio/dio.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';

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

/// 優先順（Unison → Better Lyrics 互換 / LRCLIB → YTM 公式）に従い
/// フォールバックとインメモリキャッシュを制御する歌詞リポジトリ。
class LyricsRepository {
  LyricsRepository({
    required List<LyricsProvider> providers,
    this.hitCacheTtl = const Duration(days: 7),
    this.missCacheTtl = const Duration(minutes: 15),
    DateTime Function()? clock,
  }) : _providers = List.unmodifiable(providers),
       _clock = clock ?? DateTime.now;

  final List<LyricsProvider> _providers;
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
      if (cached != null && now.isBefore(cached.expiresAt)) {
        return LyricsFetchOutcome(
          document: cached.outcome.document,
          attemptedProviders: cached.outcome.attemptedProviders,
          fromCache: true,
        );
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

      if (bestDoc == null ||
          candidate.syncLevel.priority > bestDoc.syncLevel.priority) {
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
    _cache[cacheKey] = _CacheEntry(outcome: outcome, expiresAt: now.add(ttl));

    return outcome;
  }

  void clearCache() => _cache.clear();
}

class _CacheEntry {
  const _CacheEntry({required this.outcome, required this.expiresAt});

  final LyricsFetchOutcome outcome;
  final DateTime expiresAt;
}
