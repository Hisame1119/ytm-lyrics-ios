import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_time_utils.dart';

/// 同一タイムスタンプに複数行が並ぶ LRC / 拡張 LRC のバイリンガル対訳ペアリング補助。
class LrcBilingualSupport {
  const LrcBilingualSupport._();

  static final RegExp _creditPattern = RegExp(
    r'(synced\s*by|lrc\s*by|lyrics?\s*by|作[詞词]|作曲|[編编]曲|provided\s*by|timing\s*by)',
    caseSensitive: false,
  );

  static bool isCreditHeaderGroup(int startMs, List<String> texts) {
    if (startMs != 0 || texts.isEmpty) {
      return false;
    }
    return texts.any(_creditPattern.hasMatch);
  }

  static String detectScriptLang(String text) {
    var hasKana = false;
    var hasHangul = false;
    var hasHan = false;
    var hasCyrillic = false;
    var hasLatin = false;

    for (final code in text.runes) {
      if ((code >= 0x3040 && code <= 0x309F) ||
          (code >= 0x30A0 && code <= 0x30FF) ||
          (code >= 0xFF65 && code <= 0xFF9F)) {
        hasKana = true;
      } else if ((code >= 0xAC00 && code <= 0xD7AF) ||
          (code >= 0x1100 && code <= 0x11FF) ||
          (code >= 0x3130 && code <= 0x318F)) {
        hasHangul = true;
      } else if ((code >= 0x4E00 && code <= 0x9FFF) ||
          (code >= 0x3400 && code <= 0x4DBF)) {
        hasHan = true;
      } else if (code >= 0x0400 && code <= 0x04FF) {
        hasCyrillic = true;
      } else if ((code >= 0x41 && code <= 0x5A) ||
          (code >= 0x61 && code <= 0x7A) ||
          (code >= 0x00C0 && code <= 0x024F)) {
        hasLatin = true;
      }
    }

    if (hasKana) return 'ja';
    if (hasHangul) return 'ko';
    if (hasHan && !hasKana && !hasHangul) return 'zh';
    if (hasLatin && !hasKana && !hasHangul && !hasHan && !hasCyrillic) {
      return 'en';
    }
    return '';
  }

  static _LrcScriptFamily _detectScriptFamily(String text) {
    var hasKana = false;
    var hasHangul = false;
    var hasHan = false;
    var hasCyrillic = false;
    var hasLatin = false;

    for (final code in text.runes) {
      if ((code >= 0x3040 && code <= 0x309F) ||
          (code >= 0x30A0 && code <= 0x30FF) ||
          (code >= 0xFF65 && code <= 0xFF9F)) {
        hasKana = true;
      } else if ((code >= 0xAC00 && code <= 0xD7AF) ||
          (code >= 0x1100 && code <= 0x11FF) ||
          (code >= 0x3130 && code <= 0x318F)) {
        hasHangul = true;
      } else if ((code >= 0x4E00 && code <= 0x9FFF) ||
          (code >= 0x3400 && code <= 0x4DBF)) {
        hasHan = true;
      } else if (code >= 0x0400 && code <= 0x04FF) {
        hasCyrillic = true;
      } else if ((code >= 0x41 && code <= 0x5A) ||
          (code >= 0x61 && code <= 0x7A) ||
          (code >= 0x00C0 && code <= 0x024F)) {
        hasLatin = true;
      }
    }

    if (hasKana) return _LrcScriptFamily.japanese;
    if (hasHangul) return _LrcScriptFamily.koreanHangul;
    if (hasHan) return _LrcScriptFamily.chineseHan;
    if (hasCyrillic) return _LrcScriptFamily.cyrillic;
    if (hasLatin) return _LrcScriptFamily.latin;
    return _LrcScriptFamily.other;
  }

  static bool haveDifferentScriptFamilies(String a, String b) {
    final famA = _detectScriptFamily(a);
    final famB = _detectScriptFamily(b);
    return famA != famB &&
        famA != _LrcScriptFamily.other &&
        famB != _LrcScriptFamily.other;
  }

  /// タイムスタンプ昇順・出現順でグループ化し、同一時刻の対訳ペアを構築する共通エンジン。
  static List<LyricsLine> buildGroupedLines<T>({
    required List<T> sortedEntries,
    required int Function(T entry) startMsOf,
    required String Function(T entry) rawTextOf,
    required List<T> Function(List<T> uniqueGroupItems)? reorderGroup,
    required LyricsLine Function({
      required int index,
      required T primary,
      required int? nextGroupStartMs,
      required Map<String, String> translationsByLang,
      required String? translation,
    })
    buildLine,
    String? preferredLanguage,
  }) {
    final groups = <_TimestampGroup<T>>[];
    for (final entry in sortedEntries) {
      final ts = startMsOf(entry);
      if (groups.isEmpty || groups.last.startMs != ts) {
        groups.add(_TimestampGroup<T>(startMs: ts, entries: [entry]));
      } else {
        groups.last.entries.add(entry);
      }
    }

    final prepared = <_PreparedTimestampGroup<T>>[];
    var pairedGroupCount = 0;

    for (final group in groups) {
      final unique = <T>[];
      final seenTexts = <String>{};
      for (final entry in group.entries) {
        final raw = rawTextOf(entry).trim();
        if (raw.isEmpty) {
          continue;
        }
        if (seenTexts.add(raw.toLowerCase())) {
          unique.add(entry);
        }
      }
      final isCredit = isCreditHeaderGroup(group.startMs, [
        for (final e in unique) rawTextOf(e).trim(),
      ]);
      if (!isCredit && unique.length >= 2) {
        pairedGroupCount++;
      }
      prepared.add(
        _PreparedTimestampGroup<T>(
          startMs: group.startMs,
          uniqueItems: unique,
          isCreditHeader: isCredit,
        ),
      );
    }

    final builtLines = <LyricsLine>[];

    for (var i = 0; i < prepared.length; i++) {
      final current = prepared[i];
      if (current.uniqueItems.isEmpty) {
        continue;
      }

      final nextGroupStartMs = (i + 1 < prepared.length)
          ? prepared[i + 1].startMs
          : null;

      final shouldPair =
          !current.isCreditHeader &&
          current.uniqueItems.length >= 2 &&
          (pairedGroupCount >= 2 ||
              (pairedGroupCount == 1 &&
                  current.startMs > 0 &&
                  haveDifferentScriptFamilies(
                    rawTextOf(current.uniqueItems[0]),
                    rawTextOf(current.uniqueItems[1]),
                  )));

      if (!shouldPair) {
        for (final item in current.uniqueItems) {
          builtLines.add(
            buildLine(
              index: builtLines.length,
              primary: item,
              nextGroupStartMs: nextGroupStartMs,
              translationsByLang: const {},
              translation: null,
            ),
          );
        }
        continue;
      }

      final ordered = reorderGroup != null
          ? reorderGroup(current.uniqueItems)
          : current.uniqueItems;
      final primary = ordered.first;
      final companions = ordered.sublist(1);

      final translationsByLang = <String, String>{};
      String? firstCompanionText;
      for (final comp in companions) {
        final text = rawTextOf(comp).trim();
        if (text.isEmpty) continue;
        firstCompanionText ??= text;
        final lang = detectScriptLang(text);
        if (!translationsByLang.containsKey(lang)) {
          translationsByLang[lang] = text;
        } else if (!translationsByLang.containsKey('')) {
          translationsByLang[''] = text;
        }
      }

      final immutableTranslations = Map<String, String>.unmodifiable(
        translationsByLang,
      );

      var line = buildLine(
        index: builtLines.length,
        primary: primary,
        nextGroupStartMs: nextGroupStartMs,
        translationsByLang: immutableTranslations,
        translation: firstCompanionText,
      );

      if (preferredLanguage != null && preferredLanguage.trim().isNotEmpty) {
        final resolved = line.resolveEmbeddedTranslation(preferredLanguage);
        if (resolved != line.translation) {
          line = line.copyWith(
            translation: resolved,
            clearTranslation: resolved == null,
          );
        }
      }

      builtLines.add(line);
    }

    return builtLines;
  }
}

enum _LrcScriptFamily {
  japanese,
  koreanHangul,
  chineseHan,
  cyrillic,
  latin,
  other,
}

class _TimestampGroup<T> {
  _TimestampGroup({required this.startMs, required this.entries});

  final int startMs;
  final List<T> entries;
}

class _PreparedTimestampGroup<T> {
  _PreparedTimestampGroup({
    required this.startMs,
    required this.uniqueItems,
    required this.isCreditHeader,
  });

  final int startMs;
  final List<T> uniqueItems;
  final bool isCreditHeader;
}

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
    String? preferredLanguage,
  }) {
    final normalized = rawLrc.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');

    String? parsedTitle;
    String? parsedArtist;
    String? parsedAlbum;
    String? parsedLanguage;
    var parsedOffsetMs = 0;

    final entries = <_LrcEntry>[];
    var order = 0;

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
            case 'la' || 'lang':
              final norm = normalizeLyricsLangCode(value);
              if (norm.isNotEmpty) parsedLanguage = norm;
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
          entries.add(_LrcEntry(startMs: tsMs, order: order++, text: text));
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
        sourceLanguage: parsedLanguage,
      );
    }

    entries.sort((a, b) {
      final cmp = a.startMs.compareTo(b.startMs);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });

    final builtLines = LrcBilingualSupport.buildGroupedLines<_LrcEntry>(
      sortedEntries: entries,
      startMsOf: (e) => e.startMs,
      rawTextOf: (e) => e.text,
      reorderGroup: null,
      preferredLanguage: preferredLanguage,
      buildLine:
          ({
            required int index,
            required _LrcEntry primary,
            required int? nextGroupStartMs,
            required Map<String, String> translationsByLang,
            required String? translation,
          }) {
            final endMs =
                (nextGroupStartMs != null &&
                    nextGroupStartMs >= primary.startMs)
                ? nextGroupStartMs
                : primary.startMs + 5000;
            return LyricsLine(
              index: index,
              startMs: primary.startMs,
              endMs: endMs,
              spans: const [],
              text: primary.text,
              translation: translation,
              translationsByLang: translationsByLang,
            );
          },
    );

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
      sourceLanguage: parsedLanguage,
    );
  }
}

class _LrcEntry {
  const _LrcEntry({
    required this.startMs,
    required this.order,
    required this.text,
  });

  final int startMs;
  final int order;
  final String text;
}
