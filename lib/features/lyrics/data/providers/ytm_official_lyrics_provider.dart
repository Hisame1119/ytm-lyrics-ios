import 'package:dio/dio.dart';

import '../../../ytm/data/ytm_innertube_client.dart';
import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';
import '../parsers/plain_lyrics_parser.dart';

/// Priority 3: YouTube Music 公式歌詞プロバイダ。
class YtmOfficialLyricsProvider implements LyricsProvider {
  const YtmOfficialLyricsProvider({this.client, PlainLyricsParser? parser})
    : _parser = parser ?? const PlainLyricsParser();

  final YtmApiClient? client;
  final PlainLyricsParser _parser;

  @override
  LyricsProviderType get type => LyricsProviderType.ytmOfficial;

  @override
  String get displayName => 'YouTube Music';

  @override
  Future<LyricsDocument?> fetchLyrics(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    final client = this.client;
    if (client == null || query.videoId.trim().isEmpty) {
      return null;
    }

    try {
      final data = await client.fetchOfficialLyrics(
        query.videoId,
        cancelToken: cancelToken,
      );
      if (data == null || data.text.trim().isEmpty) {
        return null;
      }

      final doc = _parser.parse(
        data.text,
        query: query,
        source: LyricsProviderType.ytmOfficial,
        attribution: LyricsAttribution(
          providerName: data.sourceFooter ?? 'YouTube Music',
          providerUrl: 'https://music.youtube.com/watch?v=${query.videoId}',
        ),
        confidence: 'official_plain',
      );
      return doc.lines.isEmpty ? null : doc;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        rethrow;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
