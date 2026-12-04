import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_time_utils.dart';

/// 標準 LRC 形式（`[mm:ss.xx]` / 複数タイムスタンプ / `[offset:]` 対応）パーサー。
class LrcParser {
  const LrcParser();

  static final RegExp _lineTagPattern = RegExp(
    r'\[(\d{1,3}:\d{2}(?:[.:]\d{1,3})?)\]',
  );
  static final RegExp _metaTagPattern = RegExp(
    r'^\s*\[([a-zA-Z]+)\s*:\s*(.*?)\s*\]\s*$',
  );
  static final RegExp _inlineWordTagPattern = RegExp(
    r'<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>',
  );

  LyricsDocument parse(
    String rawLrc, {
    required LyricsQuery query,
    required LyricsProviderType source,
    LyricsAttribution? attribution,
    String? confidence,
  }) {
    final normalized = rawLrc.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');

    String? parsedTitle;
    String? parsedArtist;
    String? parsedAlbum;
    var parsedOffsetMs = 0;

    final entries = <_LrcEntry>[];

    for (final rawLine in rawLines) {
      final line = rawLine.trimRight();
      if (line.trim().isEmpty) {
        continue;
      }

      final timeMatches = _lineTagPattern.allMatches(line).toList();
      if (timeMatches.isEmpty) {
        final metaMatch = _metaTagPattern.firstMatch(line);
        if (metaMatch != null) {
          final key = metaMatch.group(1)!.toLowerCase();
          final value = metaMatch.group(2)!.trim();
          switch (key) {
            case 'ti':
              if (value.isNotEmpty) parsedTitle = value;
            case 'ar':
              if (value.isNotEmpty) parsedArtist = value;
            case 'al':
              if (value.isNotEmpty) parsedAlbum = value;
            case 'offset':
              parsedOffsetMs = int.tryParse(value) ?? parsedOffsetMs;
          }
        }
        continue;
      }

      final text = line
          .replaceAll(_lineTagPattern, '')
          .replaceAll(_inlineWordTagPattern, '')
          .trim();

      for (final match in timeMatches) {
        final tsMs = parseTimestampMs(match.group(1)!);
        if (tsMs != null) {
          entries.add(_LrcEntry(startMs: tsMs, text: text));
        }
      }
    }

    if (entries.isEmpty) {
      return LyricsDocument(
        videoId: query.videoId,
        title: parsedTitle ?? query.title,
        artist: parsedArtist ?? query.artist,
        album: parsedAlbum ?? query.album,
        syncLevel: LyricsSyncLevel.none,
        lines: const [],
        source: source,
        attribution: attribution,
        confidence: confidence,
        defaultOffsetMs: parsedOffsetMs,
      );
    }

    entries.sort((a, b) => a.startMs.compareTo(b.startMs));

    // 空タイムスタンプ行（間奏区切り）を用いて直前行の endMs を確定し、表示行のみ構築する
    final builtLines = <LyricsLine>[];
    for (var i = 0; i < entries.length; i++) {
      final current = entries[i];
      if (current.text.isEmpty) {
        continue;
      }

      final nextStart = (i + 1 < entries.length)
          ? entries[i + 1].startMs
          : null;
      final endMs = (nextStart != null && nextStart >= current.startMs)
          ? nextStart
          : current.startMs + 5000;

      builtLines.add(
        LyricsLine(
          index: builtLines.length,
          startMs: current.startMs,
          endMs: endMs,
          spans: const [],
          text: current.text,
        ),
      );
    }

    return LyricsDocument(
      videoId: query.videoId,
      title: parsedTitle ?? query.title,
      artist: parsedArtist ?? query.artist,
      album: parsedAlbum ?? query.album,
      syncLevel: builtLines.isEmpty
          ? LyricsSyncLevel.none
          : LyricsSyncLevel.line,
      lines: builtLines,
      source: source,
      attribution: attribution,
      confidence: confidence,
      defaultOffsetMs: parsedOffsetMs,
    );
  }
}

class _LrcEntry {
  const _LrcEntry({required this.startMs, required this.text});

  final int startMs;
  final String text;
}
