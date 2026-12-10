import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';
import '../parsers/lyrics_parser_dispatcher.dart';

/// KuGou Music (Legato) 公開 API (`https://lyrics.kugou.com`) 歌詞プロバイダ。
class KugouLyricsProvider implements LyricsProvider {
  KugouLyricsProvider({
    required this.dio,
    this.parserDispatcher = const LyricsParserDispatcher(),
    String? baseUrl,
  }) : baseUrl =
           baseUrl ??
           (kIsWeb ? '/api/lyrics-proxy/kugou' : 'https://lyrics.kugou.com');

  final Dio dio;
  final LyricsParserDispatcher parserDispatcher;
  final String baseUrl;

  static const LyricsAttribution _attribution = LyricsAttribution(
    providerName: 'KuGou',
    providerUrl: 'https://www.kugou.com/',
  );

  static final RegExp _kugouMetaLine = RegExp(
    r'^\s*\[(?:id|hash|sign|qq|total|kana|language):.*\]\s*$',
    caseSensitive: false,
  );
  static final RegExp _nonAlnum = RegExp(r'[^\p{L}\p{N}]', unicode: true);

  @override
  LyricsProviderType get type => LyricsProviderType.kugou;

  @override
  String get displayName => 'KuGou';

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
      final durationMs = (query.durationSeconds ?? 0) * 1000;
      final searchParams = <String, dynamic>{
        'ver': 1,
        'man': 'yes',
        'client': 'pc',
        'keyword': '$artist-$title',
        if (durationMs > 0) 'duration': durationMs,
      };

      final searchResp = await dio.get<dynamic>(
        '$baseUrl/search',
        queryParameters: searchParams,
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
          responseType: ResponseType.json,
        ),
      );

      final searchMap = _asJsonMap(searchResp.data);
      final rawCandidates = searchMap?['candidates'];
      if (rawCandidates is! List || rawCandidates.isEmpty) {
        return null;
      }

      final best = _pickBestCandidate(
        rawCandidates,
        title: title,
        artist: artist,
        durationMs: durationMs,
      );
      if (best == null) {
        return null;
      }

      final dlResp = await dio.get<dynamic>(
        '$baseUrl/download',
        queryParameters: {
          'ver': 1,
          'client': 'pc',
          'id': best.id,
          'accesskey': best.accessKey,
          'fmt': 'lrc',
          'charset': 'utf8',
        },
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
          responseType: ResponseType.json,
        ),
      );

      final dlMap = _asJsonMap(dlResp.data);
      final encoded = dlMap?['content'];
      if (encoded is! String || encoded.trim().isEmpty) {
        return null;
      }

      final decodedBytes = base64Decode(encoded.replaceAll(RegExp(r'\s+'), ''));
      final rawLrc = utf8.decode(decodedBytes, allowMalformed: true);
      final cleaned = _stripKugouMetaTags(rawLrc);
      if (cleaned.trim().isEmpty) {
        return null;
      }

      final doc = parserDispatcher.parse(
        rawLyrics: cleaned,
        query: query,
        source: LyricsProviderType.kugou,
        formatHint: 'lrc',
        attribution: _attribution,
      );
      if (doc.lines.isEmpty && doc.syncLevel == LyricsSyncLevel.none) {
        return null;
      }
      return doc;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        rethrow;
      }
      return null;
    } on FormatException {
      return null;
    } catch (_) {
      return null;
    }
  }

  ({String id, String accessKey})? _pickBestCandidate(
    List<dynamic> candidates, {
    required String title,
    required String artist,
    required int durationMs,
  }) {
    final normTitle = _norm(title);
    final normArtist = _norm(artist);
    if (normTitle.isEmpty) {
      return null;
    }
    final hasDuration = durationMs > 0;

    ({String id, String accessKey})? best;
    var bestScore = -1 << 30;

    for (final raw in candidates) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final id = map['id']?.toString().trim() ?? '';
      final accessKey = map['accesskey']?.toString().trim() ?? '';
      if (id.isEmpty || accessKey.isEmpty) continue;

      final candDuration = (map['duration'] as num?)?.toInt() ?? 0;
      final deltaMs = (hasDuration && candDuration > 0)
          ? (candDuration - durationMs).abs()
          : 0;
      if (hasDuration && candDuration > 0 && deltaMs > 5000) {
        continue;
      }

      final candSong = _norm(map['song']?.toString() ?? '');
      final candSinger = _norm(map['singer']?.toString() ?? '');

      // 曲名の一致を必須化（短い曲名での誤爆を避けるため完全一致を基本とし、4文字以上のみ前方/包含を許容）
      final exactTitle = candSong == normTitle;
      final longContainsTitle =
          !exactTitle &&
          candSong.length >= 4 &&
          normTitle.length >= 4 &&
          (candSong.contains(normTitle) || normTitle.contains(candSong));
      if (!exactTitle && !longContainsTitle) {
        continue;
      }

      final artistMatched =
          normArtist.isNotEmpty &&
          candSinger.isNotEmpty &&
          (candSinger == normArtist ||
              (normArtist.length >= 2 &&
                  candSinger.length >= 2 &&
                  (candSinger.contains(normArtist) ||
                      normArtist.contains(candSinger))));

      // アーティスト不一致時は完全曲名一致かつ尺差 1.5 秒以内のみ許容
      if (!artistMatched) {
        if (!exactTitle ||
            !hasDuration ||
            candDuration <= 0 ||
            deltaMs > 1500) {
          continue;
        }
      }

      var score = (map['score'] as num?)?.toInt() ?? 0;
      if (exactTitle) score += 60;
      if (longContainsTitle) score += 25;
      if (artistMatched) score += 40;
      if (hasDuration && candDuration > 0) {
        score -= (deltaMs ~/ 200);
      }

      if (score > bestScore) {
        bestScore = score;
        best = (id: id, accessKey: accessKey);
      }
    }

    return best;
  }

  String _stripKugouMetaTags(String raw) {
    final normalized = raw
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    return normalized
        .split('\n')
        .where((line) => !_kugouMetaLine.hasMatch(line))
        .join('\n');
  }

  String _norm(String raw) => raw.toLowerCase().replaceAll(_nonAlnum, '');

  Map<String, dynamic>? _asJsonMap(dynamic raw) {
    dynamic decoded = raw;
    if (decoded is String) {
      decoded = jsonDecode(decoded);
    }
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return null;
  }
}
