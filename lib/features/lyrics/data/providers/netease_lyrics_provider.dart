import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';
import '../parsers/lrc_parser.dart';
import '../parsers/lyrics_parser_dispatcher.dart';

/// NetEase Cloud Music (`https://music.163.com`) 歌詞プロバイダ。
///
/// `ytm-rs` と同じく `/api/cloudsearch/pc` + `/api/song/lyric/v1` を用い、
/// 単語同期（`yrc`）・行同期（`lrc`）・対訳（`tlyric` / `ytlrc`）・
/// ローマ字（`romalrc` / `yromalrc`）を抽出する。
class NeteaseLyricsProvider implements LyricsProvider {
  NeteaseLyricsProvider({
    required this.dio,
    this.parserDispatcher = const LyricsParserDispatcher(),
    String? baseUrl,
  }) : baseUrl =
           baseUrl ??
           (kIsWeb ? '/api/lyrics-proxy/netease' : 'https://music.163.com');

  final Dio dio;
  final LyricsParserDispatcher parserDispatcher;
  final String baseUrl;

  static const LyricsAttribution _attribution = LyricsAttribution(
    providerName: 'NetEase Cloud Music',
    providerUrl: 'https://music.163.com/',
  );

  static final RegExp _yrcLinePattern = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  static final RegExp _yrcWordPattern = RegExp(r'\((\d+),(\d+),(-?\d+)\)');
  static final RegExp _nonAlnumPattern = RegExp(
    r'[^\p{L}\p{N}]',
    unicode: true,
  );
  static final RegExp _bracketSuffixPattern = RegExp(
    r'\s*(?:[\(\[（【《][^()\[\]（）【】《》]+[\)\]）】》]|-\s+[^-]+)\s*$',
  );
  static const List<String> _versionWords = [
    'live',
    'remix',
    'mix',
    'edit',
    'slowed',
    'speed',
    'nightcore',
    'reverb',
    'acoustic',
    'instrumental',
    'inst',
    'version',
    'ver',
    'cover',
    'demo',
    'karaoke',
    'remaster',
    'remastered',
  ];

  @override
  LyricsProviderType get type => LyricsProviderType.netease;

  @override
  String get displayName => 'NetEase Cloud Music';

  Options _requestOptions() {
    return Options(
      sendTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      responseType: ResponseType.json,
      headers: kIsWeb
          ? null
          : const {
              'Referer': 'https://music.163.com',
              'User-Agent': 'Mozilla/5.0',
            },
    );
  }

  @override
  Future<LyricsDocument?> fetchLyrics(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    final title = query.title.trim();
    final mainArtist = _extractMainArtist(query.artist);
    if (title.isEmpty || mainArtist.isEmpty) {
      return null;
    }

    try {
      final baseTitle = _stripTrailingTranslation(title) ?? title;
      final searchKeyword = '$baseTitle $mainArtist'.trim();
      final searchResp = await dio.get<dynamic>(
        '$baseUrl/api/cloudsearch/pc',
        queryParameters: {'s': searchKeyword, 'type': 1, 'limit': 10},
        cancelToken: cancelToken,
        options: _requestOptions(),
      );

      final searchMap = _asJsonMap(searchResp.data);
      final resultMap = searchMap?['result'];
      final songs = (resultMap is Map ? resultMap['songs'] : null);
      if (songs is! List || songs.isEmpty) {
        return null;
      }

      final durationMs = (query.durationSeconds ?? 0) * 1000;
      final candidateIds = _matchCandidateIds(
        songs: songs,
        title: title,
        artist: mainArtist,
        durationMs: durationMs,
      );
      if (candidateIds.isEmpty) {
        return null;
      }

      final primaryPayload = await _fetchLyricPayload(
        candidateIds.first,
        cancelToken: cancelToken,
      );
      if (primaryPayload == null) {
        return null;
      }

      var primaryDoc = _parseNeteasePayload(
        primaryPayload,
        query: query,
        songMs: durationMs,
      );

      // シングル盤は行同期のみでもアルバム盤が yrc（単語同期）を持つことがあるため最大 2 候補追加確認
      if ((primaryDoc == null ||
              primaryDoc.syncLevel != LyricsSyncLevel.syllable) &&
          candidateIds.length > 1) {
        final extraIds = candidateIds.skip(1).take(2);
        for (final id in extraIds) {
          if (cancelToken?.isCancelled == true) break;
          try {
            final extraPayload = await _fetchLyricPayload(
              id,
              cancelToken: cancelToken,
            );
            if (extraPayload == null) continue;
            final extraDoc = _parseNeteasePayload(
              extraPayload,
              query: query,
              songMs: durationMs,
            );
            if (extraDoc != null &&
                (primaryDoc == null ||
                    extraDoc.syncLevel.priority >
                        primaryDoc.syncLevel.priority)) {
              primaryDoc = extraDoc;
              if (primaryDoc.syncLevel == LyricsSyncLevel.syllable) {
                break;
              }
            }
          } on DioException catch (e) {
            if (CancelToken.isCancel(e)) {
              rethrow;
            }
          } catch (_) {
            // 追加候補のパース失敗で primaryDoc を失わない
          }
        }
      }

      return primaryDoc;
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

  Future<Map<String, dynamic>?> _fetchLyricPayload(
    int songId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await dio.get<dynamic>(
        '$baseUrl/api/song/lyric/v1',
        queryParameters: {'id': songId, 'lv': -1, 'tv': -1, 'rv': -1, 'yv': -1},
        cancelToken: cancelToken,
        options: _requestOptions(),
      );
      return _asJsonMap(resp.data);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        rethrow;
      }
      return null;
    }
  }

  List<int> _matchCandidateIds({
    required List<dynamic> songs,
    required String title,
    required String artist,
    required int durationMs,
  }) {
    final normTitle = _normalizeName(title);
    final strippedTitle = _stripTrailingTranslation(title);
    final normTitles = <String>{
      if (normTitle.isNotEmpty) normTitle,
      if (strippedTitle != null && _normalizeName(strippedTitle).isNotEmpty)
        _normalizeName(strippedTitle),
    };
    final normArtist = _normalizeName(artist);
    if (normTitles.isEmpty || normArtist.isEmpty) {
      return const [];
    }

    final hasDuration = durationMs > 0;
    final hits = <_NeteaseHit>[];

    for (final raw in songs) {
      if (raw is! Map) continue;
      final song = Map<String, dynamic>.from(raw);
      final id = (song['id'] as num?)?.toInt();
      if (id == null) continue;
      final lengthMs = ((song['dt'] ?? song['duration']) as num?)?.toInt() ?? 0;
      final deltaMs = (hasDuration && lengthMs > 0)
          ? (lengthMs - durationMs).abs()
          : 0;
      if (hasDuration && lengthMs > 0 && deltaMs > 4000) {
        continue;
      }

      final songNames = _extractAllNormalizedNames(song);
      final titleMatches = songNames.any(normTitles.contains);
      if (!titleMatches) {
        continue;
      }

      final rawArtists = (song['ar'] ?? song['artists']);
      final artistList = rawArtists is List ? rawArtists : const [];
      var artistMatched = false;
      for (final a in artistList) {
        if (a is! Map) continue;
        final aNames = _extractAllNormalizedNames(Map<String, dynamic>.from(a));
        if (aNames.contains(normArtist)) {
          artistMatched = true;
          break;
        }
      }

      if (!artistMatched && !(hasDuration && lengthMs > 0 && deltaMs <= 1000)) {
        continue;
      }

      final exactTitle = songNames.contains(normTitle);
      hits.add(
        _NeteaseHit(
          id: id,
          artistMatched: artistMatched,
          exactTitle: exactTitle,
          deltaMs: deltaMs,
        ),
      );
    }

    if (hits.isEmpty) {
      return const [];
    }

    final artistMatchedHits = hits.where((h) => h.artistMatched).toList();
    final pool = artistMatchedHits.isNotEmpty ? artistMatchedHits : hits;
    pool.sort((a, b) {
      if (a.exactTitle != b.exactTitle) return a.exactTitle ? -1 : 1;
      final deltaCmp = a.deltaMs.compareTo(b.deltaMs);
      return deltaCmp != 0 ? deltaCmp : a.id.compareTo(b.id);
    });
    return [for (final h in pool) h.id];
  }

  LyricsDocument? _parseNeteasePayload(
    Map<String, dynamic> payload, {
    required LyricsQuery query,
    required int songMs,
  }) {
    String lyricOf(String key) {
      final section = payload[key];
      if (section is Map && section['lyric'] is String) {
        return section['lyric'] as String;
      }
      return '';
    }

    final yrcRaw = lyricOf('yrc');
    final lrcRaw = _stripJsonCreditLines(lyricOf('lrc'));
    final ytlrcLines = _parseExtraLrc(lyricOf('ytlrc'), query);
    final yromalrcLines = _parseExtraLrc(lyricOf('yromalrc'), query);
    final tlyricLines = _parseExtraLrc(lyricOf('tlyric'), query);
    final romalrcLines = _parseExtraLrc(lyricOf('romalrc'), query);

    final yrcLines = _parseYrcLines(yrcRaw, songMs: songMs);
    if (yrcLines.isNotEmpty) {
      final enriched = _attachExtras(
        yrcLines,
        translations: ytlrcLines.isNotEmpty ? ytlrcLines : tlyricLines,
        romanizations: yromalrcLines.isNotEmpty ? yromalrcLines : romalrcLines,
        toleranceMs: ytlrcLines.isNotEmpty ? 80 : 1000,
      );
      return LyricsDocument(
        videoId: query.videoId,
        title: query.title,
        artist: query.artist,
        album: query.album,
        syncLevel: LyricsSyncLevel.syllable,
        lines: enriched,
        source: LyricsProviderType.netease,
        attribution: _attribution,
      );
    }

    if (lrcRaw.trim().isEmpty) {
      return null;
    }

    final parsed = parserDispatcher.parse(
      rawLyrics: lrcRaw,
      query: query,
      source: LyricsProviderType.netease,
      attribution: _attribution,
    );
    final cleaned = [
      for (final line in parsed.lines)
        if (!_isNoticeLine(line.text)) line,
    ];
    if (cleaned.isEmpty) {
      return null;
    }

    final reindexed = [
      for (var i = 0; i < cleaned.length; i++) cleaned[i].copyWith(index: i),
    ];
    final enriched = _attachExtras(
      reindexed,
      translations: tlyricLines,
      romanizations: romalrcLines,
      toleranceMs: 80,
    );
    return parsed.copyWith(lines: enriched);
  }

  List<LyricsLine> _parseYrcLines(String rawYrc, {required int songMs}) {
    if (rawYrc.trim().isEmpty) {
      return const [];
    }

    final normalized = rawYrc.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final parsed = <LyricsLine>[];

    for (final rawLine in normalized.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty || trimmed.startsWith('{')) {
        continue;
      }
      final lineMatch = _yrcLinePattern.firstMatch(trimmed);
      if (lineMatch == null) continue;
      final lineStartMs = int.tryParse(lineMatch.group(1)!);
      final lineDurMs = int.tryParse(lineMatch.group(2)!);
      final body = lineMatch.group(3) ?? '';
      if (lineStartMs == null || lineDurMs == null || body.isEmpty) {
        continue;
      }

      final wordMatches = _yrcWordPattern.allMatches(body).toList();
      if (wordMatches.isEmpty) continue;

      final spans = <LyricsSpan>[];
      for (var i = 0; i < wordMatches.length; i++) {
        final m = wordMatches[i];
        final wStart = int.tryParse(m.group(1)!);
        final wDur = int.tryParse(m.group(2)!);
        if (wStart == null || wDur == null) continue;
        final textEnd = (i + 1 < wordMatches.length)
            ? wordMatches[i + 1].start
            : body.length;
        final rawText = body.substring(m.end, textEnd);
        if (rawText.trim().isEmpty) continue;
        final trimmedLeft = rawText.trimLeft();
        final hasTrailingSpace = trimmedLeft != trimmedLeft.trimRight();
        final clean = trimmedLeft.trimRight();
        if (clean.isEmpty) continue;
        spans.add(
          LyricsSpan(
            text: clean,
            startMs: wStart,
            endMs: wStart + (wDur > 0 ? wDur : 200),
            hasTrailingSpace: hasTrailingSpace,
          ),
        );
      }

      final fullText = spans.map((s) => s.displayText).join().trim();
      if (fullText.isEmpty || _isNoticeLine(fullText)) {
        continue;
      }

      final computedEnd = lineDurMs > 0
          ? lineStartMs + lineDurMs
          : (spans.isNotEmpty ? spans.last.endMs : lineStartMs + 4000);
      parsed.add(
        LyricsLine(
          index: parsed.length,
          startMs: lineStartMs,
          endMs: computedEnd,
          spans: spans,
          text: fullText,
        ),
      );
    }

    if (parsed.isEmpty) {
      return const [];
    }

    parsed.sort((a, b) => a.startMs.compareTo(b.startMs));
    return [
      for (var i = 0; i < parsed.length; i++)
        parsed[i].copyWith(
          index: i,
          endMs: parsed[i].endMs > parsed[i].startMs
              ? parsed[i].endMs
              : (i + 1 < parsed.length
                    ? parsed[i + 1].startMs
                    : (songMs > parsed[i].startMs
                          ? songMs
                          : parsed[i].startMs + 4000)),
        ),
    ];
  }

  List<LyricsLine> _parseExtraLrc(String raw, LyricsQuery query) {
    final cleaned = _stripJsonCreditLines(raw).trim();
    if (cleaned.isEmpty) return const [];
    final doc = const LrcParser().parse(
      cleaned,
      query: query,
      source: LyricsProviderType.netease,
    );
    return [
      for (final line in doc.lines)
        if (line.text.trim().isNotEmpty && !_isNoticeLine(line.text)) line,
    ];
  }

  List<LyricsLine> _attachExtras(
    List<LyricsLine> lines, {
    required List<LyricsLine> translations,
    required List<LyricsLine> romanizations,
    required int toleranceMs,
  }) {
    if (translations.isEmpty && romanizations.isEmpty) {
      return lines;
    }
    final result = List<LyricsLine>.from(lines);

    void attach(List<LyricsLine> extras, {required bool isRoman}) {
      final bestDeltaForLine = <int, int>{};
      for (final extra in extras) {
        final extraText = extra.text.trim();
        if (extraText.isEmpty) continue;
        var bestIdx = -1;
        var bestDelta = toleranceMs;
        for (var i = 0; i < result.length; i++) {
          final delta = (result[i].startMs - extra.startMs).abs();
          if (delta <= bestDelta) {
            bestDelta = delta;
            bestIdx = i;
          }
        }
        if (bestIdx < 0) continue;
        final prevDelta = bestDeltaForLine[bestIdx];
        if (prevDelta != null && prevDelta <= bestDelta) {
          continue;
        }
        final current = result[bestIdx];
        if (current.text.trim() == extraText) continue;
        bestDeltaForLine[bestIdx] = bestDelta;
        if (isRoman) {
          result[bestIdx] = current.copyWith(transliteration: extraText);
        } else {
          final nextMap = Map<String, String>.from(current.translationsByLang);
          nextMap['zh-hans'] = extraText;
          result[bestIdx] = current.copyWith(
            translationsByLang: Map<String, String>.unmodifiable(nextMap),
          );
        }
      }
    }

    attach(translations, isRoman: false);
    attach(romanizations, isRoman: true);
    return result;
  }

  String _stripJsonCreditLines(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    return normalized
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('{'))
        .join('\n');
  }

  bool _isNoticeLine(String text) {
    final trimmed = text.trim();
    return trimmed.contains('纯音乐，请欣赏') ||
        trimmed.startsWith('版权') ||
        trimmed.contains('作词 :') ||
        trimmed.contains('作曲 :');
  }

  String _extractMainArtist(String rawArtist) {
    final trimmed = rawArtist.trim();
    if (trimmed.isEmpty) return '';
    return trimmed
        .split(
          RegExp(r'\s*(?:,|、|&|/| feat\.| ft\.|×)\s*', caseSensitive: false),
        )
        .first
        .trim();
  }

  String? _stripTrailingTranslation(String title) {
    final match = _bracketSuffixPattern.firstMatch(title);
    if (match == null) return null;
    final suffixLower = match.group(0)!.toLowerCase();
    for (final w in _versionWords) {
      if (suffixLower.contains(w)) {
        return null;
      }
    }
    final stripped = title.substring(0, match.start).trim();
    return stripped.isEmpty ? null : stripped;
  }

  List<String> _extractAllNormalizedNames(Map<String, dynamic> map) {
    final result = <String>[];
    void add(dynamic raw) {
      if (raw is String) {
        final norm = _normalizeName(raw);
        if (norm.isNotEmpty) result.add(norm);
      } else if (raw is List) {
        for (final item in raw) {
          add(item);
        }
      }
    }

    add(map['name']);
    add(map['alia']);
    add(map['alias']);
    add(map['tns']);
    add(map['transNames']);
    return result;
  }

  String _normalizeName(String raw) {
    return raw.toLowerCase().replaceAll(_nonAlnumPattern, '');
  }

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

class _NeteaseHit {
  const _NeteaseHit({
    required this.id,
    required this.artistMatched,
    required this.exactTitle,
    required this.deltaMs,
  });

  final int id;
  final bool artistMatched;
  final bool exactTitle;
  final int deltaMs;
}
