import 'package:dio/dio.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';
import '../parsers/lyrics_parser_dispatcher.dart';

/// Priority 2: LRCLIB (`https://lrclib.net/api/get`, `/api/search`)
class LrclibLyricsProvider implements LyricsProvider {
  LrclibLyricsProvider({
    required this.dio,
    this.parserDispatcher = const LyricsParserDispatcher(),
    this.baseUrl = 'https://lrclib.net',
  });

  final Dio dio;
  final LyricsParserDispatcher parserDispatcher;
  final String baseUrl;

  @override
  LyricsProviderType get type => LyricsProviderType.lrclib;

  @override
  String get displayName => 'LRCLIB';

  @override
  Future<LyricsDocument?> fetchLyrics(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    final title = query.title.trim();
    final artist = query.artist.trim();
    if (title.isEmpty || artist.isEmpty) {
      return null;
    }

    try {
      final exact = await _fetchExact(query, cancelToken: cancelToken);
      if (exact != null) {
        return exact;
      }

      return await _fetchViaSearch(query, cancelToken: cancelToken);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        rethrow;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<LyricsDocument?> _fetchExact(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    try {
      final params = <String, dynamic>{
        'track_name': query.title.trim(),
        'artist_name': query.artist.trim(),
      };
      final album = query.album?.trim();
      if (album != null && album.isNotEmpty) {
        params['album_name'] = album;
      }
      if (query.durationSeconds != null && query.durationSeconds! > 0) {
        params['duration'] = query.durationSeconds;
      }

      final response = await dio.get<dynamic>(
        '$baseUrl/api/get',
        queryParameters: params,
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: const Duration(seconds: 7),
          receiveTimeout: const Duration(seconds: 7),
          responseType: ResponseType.json,
        ),
      );

      final data = response.data;
      if (data is! Map<String, dynamic>) {
        return null;
      }
      return _mapItemToDocument(data, query);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        rethrow;
      }
      return null;
    }
  }

  Future<LyricsDocument?> _fetchViaSearch(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    try {
      final params = <String, dynamic>{
        'track_name': query.title.trim(),
        'artist_name': query.artist.trim(),
      };
      final album = query.album?.trim();
      if (album != null && album.isNotEmpty) {
        params['album_name'] = album;
      }

      final response = await dio.get<dynamic>(
        '$baseUrl/api/search',
        queryParameters: params,
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: const Duration(seconds: 7),
          receiveTimeout: const Duration(seconds: 7),
          responseType: ResponseType.json,
        ),
      );

      final data = response.data;
      if (data is! List || data.isEmpty) {
        return null;
      }

      final candidates = data.whereType<Map<String, dynamic>>().toList();
      if (candidates.isEmpty) {
        return null;
      }

      // 再生時間 ±3 秒以内の候補を優先し、その中から同期精度最高のものを選択する
      final targetSec = query.durationSeconds;
      final durationMatched = targetSec != null && targetSec > 0
          ? candidates.where((item) {
              final dur = (item['duration'] as num?)?.round();
              if (dur == null) return true;
              return (dur - targetSec).abs() <= 3;
            }).toList()
          : candidates;

      final pool = durationMatched.isNotEmpty ? durationMatched : candidates;

      LyricsDocument? best;
      for (final item in pool) {
        final doc = _mapItemToDocument(item, query);
        if (doc == null) {
          continue;
        }
        final prefer =
            best == null ||
            doc.syncLevel.priority > best.syncLevel.priority ||
            (doc.syncLevel.priority == best.syncLevel.priority &&
                doc.hasEmbeddedTranslations &&
                !best.hasEmbeddedTranslations);
        if (prefer) {
          best = doc;
          if (best.syncLevel == LyricsSyncLevel.syllable &&
              best.hasEmbeddedTranslations) {
            break;
          }
        }
      }
      return best;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        rethrow;
      }
      return null;
    }
  }

  LyricsDocument? _mapItemToDocument(
    Map<String, dynamic> item,
    LyricsQuery query,
  ) {
    const attribution = LyricsAttribution(
      providerName: 'LRCLIB',
      providerUrl: 'https://lrclib.net/',
    );

    final instrumental = item['instrumental'] == true;
    if (instrumental) {
      return LyricsDocument(
        videoId: query.videoId,
        title: (item['trackName'] as String?) ?? query.title,
        artist: (item['artistName'] as String?) ?? query.artist,
        album: (item['albumName'] as String?) ?? query.album,
        syncLevel: LyricsSyncLevel.instrumental,
        lines: const [],
        source: LyricsProviderType.lrclib,
        attribution: attribution,
      );
    }

    final syncedLyrics = item['syncedLyrics'] as String?;
    final plainLyrics = item['plainLyrics'] as String?;

    final raw = (syncedLyrics != null && syncedLyrics.trim().isNotEmpty)
        ? syncedLyrics
        : ((plainLyrics != null && plainLyrics.trim().isNotEmpty)
              ? plainLyrics
              : null);
    if (raw == null) {
      return null;
    }

    final doc = parserDispatcher.parse(
      rawLyrics: raw,
      query: LyricsQuery(
        videoId: query.videoId,
        title: (item['trackName'] as String?) ?? query.title,
        artist: (item['artistName'] as String?) ?? query.artist,
        album: (item['albumName'] as String?) ?? query.album,
        durationSeconds: query.durationSeconds,
      ),
      source: LyricsProviderType.lrclib,
      attribution: attribution,
    );

    if (doc.lines.isEmpty && doc.syncLevel == LyricsSyncLevel.none) {
      return null;
    }
    return doc;
  }
}
