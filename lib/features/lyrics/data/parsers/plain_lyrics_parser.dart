import '../../domain/lyrics_models.dart';

/// タイムスタンプを持たないプレーンテキスト歌詞パーサー。
class PlainLyricsParser {
  const PlainLyricsParser();

  LyricsDocument parse(
    String rawText, {
    required LyricsQuery query,
    required LyricsProviderType source,
    LyricsAttribution? attribution,
    String? confidence,
  }) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');

    final lines = <LyricsLine>[];
    for (final raw in rawLines) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      lines.add(
        LyricsLine(
          index: lines.length,
          startMs: 0,
          endMs: 0,
          spans: const [],
          text: trimmed,
        ),
      );
    }

    return LyricsDocument(
      videoId: query.videoId,
      title: query.title,
      artist: query.artist,
      album: query.album,
      syncLevel: lines.isEmpty ? LyricsSyncLevel.none : LyricsSyncLevel.plain,
      lines: lines,
      source: source,
      attribution: attribution,
      confidence: confidence,
    );
  }
}
