import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_time_utils.dart';

/// 拡張 LRC 形式（`[mm:ss.xx] <mm:ss.xx>word ...`）パーサー。
class EnhancedLrcParser {
  const EnhancedLrcParser();

  static final RegExp _lineTagPattern = RegExp(
    r'\[(\d{1,3}:\d{2}(?:[.:]\d{1,3})?)\]',
  );
  static final RegExp _wordTagPattern = RegExp(
    r'<(\d{1,3}:\d{2}(?:[.:]\d{1,3})?)>',
  );
  static final RegExp _metaTagPattern = RegExp(
    r'^\s*\[([a-zA-Z]+)\s*:\s*(.*?)\s*\]\s*$',
  );

  LyricsDocument parse(
    String rawEnhancedLrc, {
    required LyricsQuery query,
    required LyricsProviderType source,
    LyricsAttribution? attribution,
    String? confidence,
  }) {
    final normalized = rawEnhancedLrc
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');

    String? parsedTitle;
    String? parsedArtist;
    String? parsedAlbum;
    var parsedOffsetMs = 0;

    final entries = <_EnhancedEntry>[];

    for (final rawLine in rawLines) {
      final line = rawLine.trimRight();
      if (line.trim().isEmpty) {
        continue;
      }

      final lineMatches = _lineTagPattern.allMatches(line).toList();
      if (lineMatches.isEmpty) {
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

      final body = line.replaceAll(_lineTagPattern, '');
      final wordTokens = _parseWordTokens(body);

      for (final lineMatch in lineMatches) {
        final lineStartMs = parseTimestampMs(lineMatch.group(1)!);
        if (lineStartMs == null) {
          continue;
        }
        entries.add(
          _EnhancedEntry(
            startMs: lineStartMs,
            body: body.trim(),
            tokens: wordTokens,
          ),
        );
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

    final builtLines = <LyricsLine>[];
    var hasAnyWordSpans = false;

    for (var i = 0; i < entries.length; i++) {
      final current = entries[i];
      final nextLineStart = (i + 1 < entries.length)
          ? entries[i + 1].startMs
          : null;

      if (current.body.isEmpty && current.tokens.isEmpty) {
        continue;
      }

      final spans = _finalizeSpans(
        current.tokens,
        lineStartMs: current.startMs,
        nextLineStartMs: nextLineStart,
      );
      if (spans.isNotEmpty) {
        hasAnyWordSpans = true;
      }

      final text = spans.isNotEmpty
          ? spans.map((s) => s.displayText).join().trim()
          : current.body.replaceAll(_wordTagPattern, '').trim();
      if (text.isEmpty) {
        continue;
      }

      var lineEndMs =
          (nextLineStart != null && nextLineStart >= current.startMs)
          ? nextLineStart
          : current.startMs + 5000;
      if (spans.isNotEmpty &&
          spans.last.endMs > lineEndMs &&
          nextLineStart == null) {
        lineEndMs = spans.last.endMs;
      }
      if (spans.isNotEmpty && current.tokens.lastOrNull?.isEndMarker == true) {
        final explicitEnd = current.tokens.last.startMs;
        if (explicitEnd >= current.startMs &&
            (nextLineStart == null || explicitEnd <= nextLineStart)) {
          lineEndMs = explicitEnd;
        }
      }

      builtLines.add(
        LyricsLine(
          index: builtLines.length,
          startMs: current.startMs,
          endMs: lineEndMs,
          spans: spans,
          text: text,
        ),
      );
    }

    final syncLevel = builtLines.isEmpty
        ? LyricsSyncLevel.none
        : (hasAnyWordSpans ? LyricsSyncLevel.syllable : LyricsSyncLevel.line);

    return LyricsDocument(
      videoId: query.videoId,
      title: parsedTitle ?? query.title,
      artist: parsedArtist ?? query.artist,
      album: parsedAlbum ?? query.album,
      syncLevel: syncLevel,
      lines: builtLines,
      source: source,
      attribution: attribution,
      confidence: confidence,
      defaultOffsetMs: parsedOffsetMs,
    );
  }

  List<_RawWordToken> _parseWordTokens(String body) {
    final matches = _wordTagPattern.allMatches(body).toList();
    if (matches.isEmpty) {
      return const [];
    }

    final tokens = <_RawWordToken>[];

    // 最初の <mm:ss> より前にテキストがある場合
    final leading = body.substring(0, matches.first.start);
    if (leading.trim().isNotEmpty) {
      final firstTagMs = parseTimestampMs(matches.first.group(1)!);
      if (firstTagMs != null) {
        tokens.add(
          _RawWordToken(
            startMs: 0,
            rawText: leading,
            isLeadingWithoutTag: true,
          ),
        );
      }
    }

    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final tsMs = parseTimestampMs(match.group(1)!);
      if (tsMs == null) {
        continue;
      }
      final sliceStart = match.end;
      final sliceEnd = (i + 1 < matches.length)
          ? matches[i + 1].start
          : body.length;
      final rawText = body.substring(sliceStart, sliceEnd);

      if (rawText.trim().isEmpty) {
        // 行末に終了時刻マーカー <mm:ss> が置かれるケース
        if (i == matches.length - 1) {
          tokens.add(
            _RawWordToken(startMs: tsMs, rawText: '', isEndMarker: true),
          );
        }
        continue;
      }

      tokens.add(_RawWordToken(startMs: tsMs, rawText: rawText));
    }

    return tokens;
  }

  List<LyricsSpan> _finalizeSpans(
    List<_RawWordToken> tokens, {
    required int lineStartMs,
    required int? nextLineStartMs,
  }) {
    if (tokens.isEmpty) {
      return const [];
    }

    final nonMarker = tokens.where((t) => !t.isEndMarker).toList();
    if (nonMarker.isEmpty) {
      return const [];
    }

    final endMarkerMs = tokens.last.isEndMarker ? tokens.last.startMs : null;

    final spans = <LyricsSpan>[];
    for (var i = 0; i < nonMarker.length; i++) {
      final token = nonMarker[i];
      final startMs = token.isLeadingWithoutTag ? lineStartMs : token.startMs;

      int endMs;
      if (i + 1 < nonMarker.length) {
        final nextStart = nonMarker[i + 1].startMs;
        endMs = nextStart >= startMs ? nextStart : startMs;
      } else if (endMarkerMs != null && endMarkerMs >= startMs) {
        endMs = endMarkerMs;
      } else if (nextLineStartMs != null && nextLineStartMs >= startMs) {
        endMs = nextLineStartMs;
      } else {
        endMs = startMs + 600;
      }

      final trimmedLeft = token.rawText.trimLeft();
      final hasTrailingSpace =
          trimmedLeft.isNotEmpty && trimmedLeft != trimmedLeft.trimRight();
      final cleanText = trimmedLeft.trimRight();
      if (cleanText.isEmpty) {
        continue;
      }

      spans.add(
        LyricsSpan(
          text: cleanText,
          startMs: startMs,
          endMs: endMs,
          hasTrailingSpace: hasTrailingSpace,
        ),
      );
    }

    return spans;
  }
}

class _EnhancedEntry {
  const _EnhancedEntry({
    required this.startMs,
    required this.body,
    required this.tokens,
  });

  final int startMs;
  final String body;
  final List<_RawWordToken> tokens;
}

class _RawWordToken {
  const _RawWordToken({
    required this.startMs,
    required this.rawText,
    this.isEndMarker = false,
    this.isLeadingWithoutTag = false,
  });

  final int startMs;
  final String rawText;
  final bool isEndMarker;
  final bool isLeadingWithoutTag;
}
