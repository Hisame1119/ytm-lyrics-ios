import 'dart:convert';

import 'package:dio/dio.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';
import '../parsers/lyrics_parser_dispatcher.dart';

/// Priority 2: LyricsPlus / Better Lyrics 互換 TTML プロバイダ
/// (`https://lyricsplus.prjktla.my.id/v1/ttml/get`)。
class LyricsPlusTtmlProvider implements LyricsProvider {
  LyricsPlusTtmlProvider({
    required this.dio,
    this.parserDispatcher = const LyricsParserDispatcher(),
    this.baseUrl = 'https://lyricsplus.prjktla.my.id',
  });

  final Dio dio;
  final LyricsParserDispatcher parserDispatcher;
  final String baseUrl;

  @override
  LyricsProviderType get type => LyricsProviderType.betterLyricsCompat;

  @override
  String get displayName => 'LyricsPlus';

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
      final initialData = await _requestTtmlPayload(
        title: title,
        artist: artist,
        cancelToken: cancelToken,
      );
      if (initialData == null) {
        return null;
      }

      var chosenData = initialData;
      final targetDuration = query.durationSeconds;
      final initialDuration = _extractMetadataDurationSec(initialData);

      if (targetDuration != null &&
          targetDuration > 0 &&
          initialDuration != null &&
          initialDuration > 0 &&
          (initialDuration - targetDuration).abs() > 15) {
        final album = query.album?.trim();
        final durationMatchedData = await _requestTtmlPayload(
          title: title,
          artist: artist,
          album: (album != null && album.isNotEmpty) ? album : null,
          durationSeconds: targetDuration,
          cancelToken: cancelToken,
        );

        if (durationMatchedData != null) {
          final retryDuration = _extractMetadataDurationSec(
            durationMatchedData,
          );
          if (retryDuration == null ||
              retryDuration <= 0 ||
              (retryDuration - targetDuration).abs() <= 15 ||
              (retryDuration - targetDuration).abs() <
                  (initialDuration - targetDuration).abs()) {
            chosenData = durationMatchedData;
          }
        }
      }

      final chosenDuration = _extractMetadataDurationSec(chosenData);
      if (targetDuration != null &&
          targetDuration > 0 &&
          chosenDuration != null &&
          chosenDuration > 0 &&
          (chosenDuration - targetDuration).abs() > 30) {
        return null;
      }

      final rawTtml = chosenData['ttml'];
      if (rawTtml is! String || rawTtml.trim().isEmpty) {
        return null;
      }

      final winnerSource = _extractWinnerSource(chosenData);
      final normalizedWinner = winnerSource?.trim();
      final providerName =
          (normalizedWinner != null && normalizedWinner.isNotEmpty)
          ? 'LyricsPlus ($normalizedWinner)'
          : 'LyricsPlus';

      final attribution = LyricsAttribution(
        providerName: providerName,
        providerUrl: '$baseUrl/',
      );

      final doc = parserDispatcher.parse(
        rawLyrics: rawTtml,
        query: query,
        source: LyricsProviderType.betterLyricsCompat,
        formatHint: 'ttml',
        attribution: attribution,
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

  Future<Map<String, dynamic>?> _requestTtmlPayload({
    required String title,
    required String artist,
    String? album,
    int? durationSeconds,
    CancelToken? cancelToken,
  }) async {
    try {
      final params = <String, dynamic>{'title': title, 'artist': artist};
      if (album != null && album.isNotEmpty) {
        params['album'] = album;
      }
      if (durationSeconds != null && durationSeconds > 0) {
        params['duration'] = durationSeconds;
      }

      final response = await dio.get<dynamic>(
        '$baseUrl/v1/ttml/get',
        queryParameters: params,
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: const Duration(seconds: 7),
          receiveTimeout: const Duration(seconds: 7),
          responseType: ResponseType.json,
        ),
      );

      dynamic body = response.data;
      if (body is String) {
        body = jsonDecode(body);
      }
      if (body is! Map) {
        return null;
      }
      final map = Map<String, dynamic>.from(body);
      final ttml = map['ttml'];
      if (ttml is! String || ttml.trim().isEmpty) {
        return null;
      }
      return map;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        rethrow;
      }
      return null;
    }
  }

  int? _extractMetadataDurationSec(Map<String, dynamic> data) {
    final processing = data['processingTime'];
    if (processing is! Map) return null;
    final meta = processing['selectedSongMetadata'];
    if (meta is! Map) return null;
    final rawDur = meta['duration'];
    if (rawDur is num && rawDur > 0) {
      return rawDur.round();
    }
    return null;
  }

  String? _extractWinnerSource(Map<String, dynamic> data) {
    final processing = data['processingTime'];
    if (processing is! Map) return null;
    final winner = processing['winnerSource'];
    return winner is String ? winner : null;
  }
}
