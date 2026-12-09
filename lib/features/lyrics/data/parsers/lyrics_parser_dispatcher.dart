import '../../domain/lyrics_models.dart';
import 'enhanced_lrc_parser.dart';
import 'lrc_parser.dart';
import 'plain_lyrics_parser.dart';
import 'ttml_parser.dart';

/// 歌詞フォーマット（TTML / 拡張 LRC / 通常 LRC / Plain）を判別し適切なパーサーへ振り分ける。
class LyricsParserDispatcher {
  const LyricsParserDispatcher({
    this.ttmlParser = const TtmlParser(),
    this.enhancedLrcParser = const EnhancedLrcParser(),
    this.lrcParser = const LrcParser(),
    this.plainLyricsParser = const PlainLyricsParser(),
  });

  final TtmlParser ttmlParser;
  final EnhancedLrcParser enhancedLrcParser;
  final LrcParser lrcParser;
  final PlainLyricsParser plainLyricsParser;

  static final RegExp _enhancedWordTag = RegExp(
    r'<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>',
  );
  static final RegExp _lrcLineTag = RegExp(
    r'\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]',
  );

  LyricsDocument parse({
    required String rawLyrics,
    required LyricsQuery query,
    required LyricsProviderType source,
    String? formatHint,
    String? syncTypeHint,
    LyricsAttribution? attribution,
    String? confidence,
    String? preferredLanguage,
  }) {
    final trimmed = rawLyrics.trim();
    if (trimmed.isEmpty) {
      return LyricsDocument(
        videoId: query.videoId,
        title: query.title,
        artist: query.artist,
        album: query.album,
        syncLevel: LyricsSyncLevel.none,
        lines: const [],
        source: source,
        attribution: attribution,
        confidence: confidence,
      );
    }

    final normalizedFormat = formatHint?.trim().toLowerCase();
    final looksLikeTtml =
        normalizedFormat == 'ttml' ||
        trimmed.startsWith('<?xml') ||
        trimmed.startsWith('<tt') ||
        trimmed.contains('<tt ');

    if (looksLikeTtml) {
      return ttmlParser.parse(
        trimmed,
        query: query,
        source: source,
        attribution: attribution,
        confidence: confidence,
        syncTypeHint: syncTypeHint,
        preferredLanguage: preferredLanguage,
      );
    }

    if (_enhancedWordTag.hasMatch(trimmed)) {
      return enhancedLrcParser.parse(
        trimmed,
        query: query,
        source: source,
        attribution: attribution,
        confidence: confidence,
        preferredLanguage: preferredLanguage,
      );
    }

    if (normalizedFormat == 'lrc' || _lrcLineTag.hasMatch(trimmed)) {
      return lrcParser.parse(
        trimmed,
        query: query,
        source: source,
        attribution: attribution,
        confidence: confidence,
        preferredLanguage: preferredLanguage,
      );
    }

    return plainLyricsParser.parse(
      trimmed,
      query: query,
      source: source,
      attribution: attribution,
      confidence: confidence,
    );
  }
}
