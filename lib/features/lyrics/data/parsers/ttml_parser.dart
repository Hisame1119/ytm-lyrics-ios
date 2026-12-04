import 'package:xml/xml.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_time_utils.dart';

/// W3C TTML および Apple Music / Better Lyrics 拡張 TTML パーサー。
///
/// `ttm:role="x-bg"`（バックボーカル）、`ttm:agent`（複数ボーカル）、
/// `<translations>` / `<transliterations>` / インライン翻訳・ローマ字、
/// および CJK・欧文のスペース規則に対応する。
class TtmlParser {
  const TtmlParser();

  LyricsDocument parse(
    String rawTtml, {
    required LyricsQuery query,
    required LyricsProviderType source,
    LyricsAttribution? attribution,
    String? confidence,
    String? syncTypeHint,
  }) {
    final document = XmlDocument.parse(rawTtml);
    final root = document.rootElement;

    final agents = <String>[];
    final translationsByKey = <String, String>{};
    final transliterationsByKey = <String, String>{};
    final transliterationSpansByKey = <String, List<_RawTtmlSpan>>{};

    _extractHeadMetadata(
      root,
      agents: agents,
      translationsByKey: translationsByKey,
      transliterationsByKey: transliterationsByKey,
      transliterationSpansByKey: transliterationSpansByKey,
    );

    final rawLines = <_PendingTtmlLine>[];
    final bodies = root.children.whereType<XmlElement>().where(
      (e) => e.name.local == 'body',
    );

    for (final body in bodies) {
      _collectParagraphs(
        body,
        rawLines: rawLines,
        agents: agents,
        translationsByKey: translationsByKey,
        transliterationsByKey: transliterationsByKey,
        transliterationSpansByKey: transliterationSpansByKey,
        inheritedAgentId: null,
        inheritedBg: false,
      );
    }

    // body 要素を持たない断片 TTML へのフォールバック
    if (bodies.isEmpty) {
      _collectParagraphs(
        root,
        rawLines: rawLines,
        agents: agents,
        translationsByKey: translationsByKey,
        transliterationsByKey: transliterationsByKey,
        transliterationSpansByKey: transliterationSpansByKey,
        inheritedAgentId: null,
        inheritedBg: false,
      );
    }

    if (rawLines.isEmpty) {
      return LyricsDocument(
        videoId: query.videoId,
        title: query.title,
        artist: query.artist,
        album: query.album,
        syncLevel: LyricsSyncLevel.none,
        lines: const [],
        agents: agents,
        source: source,
        attribution: attribution,
        confidence: confidence,
      );
    }

    rawLines.sort((a, b) => a.startMs.compareTo(b.startMs));

    final finalizedLines = <LyricsLine>[];
    var hasAnyTimedSpans = false;
    var hasAnyLineTiming = false;

    for (var i = 0; i < rawLines.length; i++) {
      final current = rawLines[i];
      final nextStart = (i + 1 < rawLines.length)
          ? rawLines[i + 1].startMs
          : null;

      final lastSpanEnd = current.spans.isNotEmpty
          ? current.spans.last.endMs
          : null;
      var lineEndMs = current.endMs;
      if (lineEndMs == null || lineEndMs < current.startMs) {
        if (lastSpanEnd != null && lastSpanEnd > current.startMs) {
          lineEndMs = lastSpanEnd;
        } else if (nextStart != null && nextStart > current.startMs) {
          lineEndMs = nextStart;
        } else if (current.hasTiming) {
          lineEndMs = current.startMs + 5000;
        } else {
          lineEndMs = 0;
        }
      }

      final finalizedSpans = _finalizeSpanTimings(
        current.spans,
        lineStartMs: current.startMs,
        lineEndMs: lineEndMs,
      );
      final finalizedBgSpans = _finalizeSpanTimings(
        current.backgroundVocals,
        lineStartMs: current.startMs,
        lineEndMs: lineEndMs,
      );
      final finalizedTranslitSpans = _finalizeSpanTimings(
        current.transliterationSpans,
        lineStartMs: current.startMs,
        lineEndMs: lineEndMs,
      );

      if (finalizedSpans.isNotEmpty) {
        hasAnyTimedSpans = true;
      }
      if (current.hasTiming) {
        hasAnyLineTiming = true;
      }

      finalizedLines.add(
        LyricsLine(
          index: finalizedLines.length,
          startMs: current.startMs,
          endMs: lineEndMs,
          spans: finalizedSpans,
          text: current.text,
          agentId: current.agentId,
          isBackgroundVocal: current.isBackgroundVocal,
          backgroundVocals: finalizedBgSpans,
          translation: current.translation,
          transliteration: current.transliteration,
          transliterationSpans: finalizedTranslitSpans,
        ),
      );
    }

    LyricsSyncLevel syncLevel;
    if (hasAnyTimedSpans && syncTypeHint?.toLowerCase() != 'linesync') {
      syncLevel = LyricsSyncLevel.syllable;
    } else if (hasAnyTimedSpans) {
      syncLevel = LyricsSyncLevel.syllable;
    } else if (hasAnyLineTiming) {
      syncLevel = LyricsSyncLevel.line;
    } else {
      syncLevel = LyricsSyncLevel.plain;
    }

    return LyricsDocument(
      videoId: query.videoId,
      title: query.title,
      artist: query.artist,
      album: query.album,
      syncLevel: syncLevel,
      lines: finalizedLines,
      agents: agents,
      source: source,
      attribution: attribution,
      confidence: confidence,
    );
  }

  void _extractHeadMetadata(
    XmlElement root, {
    required List<String> agents,
    required Map<String, String> translationsByKey,
    required Map<String, String> transliterationsByKey,
    required Map<String, List<_RawTtmlSpan>> transliterationSpansByKey,
  }) {
    final heads = root.children.whereType<XmlElement>().where(
      (e) => e.name.local == 'head',
    );

    for (final head in heads) {
      for (final element in head.descendants.whereType<XmlElement>()) {
        switch (element.name.local) {
          case 'agent':
            final id = _attr(element, 'id');
            if (id != null && id.isNotEmpty && !agents.contains(id)) {
              agents.add(id);
            }
          case 'translation':
            _collectKeyedTextEntries(element, translationsByKey);
          case 'transliteration':
            _collectKeyedTransliterations(
              element,
              textTarget: transliterationsByKey,
              spansTarget: transliterationSpansByKey,
            );
        }
      }
    }
  }

  void _collectKeyedTextEntries(
    XmlElement container,
    Map<String, String> target,
  ) {
    for (final child in container.descendants.whereType<XmlElement>()) {
      if (child.name.local != 'text') {
        continue;
      }
      final key = _attr(child, 'for');
      if (key == null || key.isEmpty) {
        continue;
      }
      final extracted = _extractPlainElementText(child);
      if (extracted.isNotEmpty) {
        target.putIfAbsent(key, () => extracted);
      }
    }
  }

  void _collectKeyedTransliterations(
    XmlElement container, {
    required Map<String, String> textTarget,
    required Map<String, List<_RawTtmlSpan>> spansTarget,
  }) {
    for (final child in container.descendants.whereType<XmlElement>()) {
      if (child.name.local != 'text') {
        continue;
      }
      final key = _attr(child, 'for');
      if (key == null || key.isEmpty) {
        continue;
      }

      final extractedSpans = <_RawTtmlSpan>[];
      _collectSimpleSpans(child, extractedSpans);
      if (extractedSpans.isNotEmpty) {
        extractedSpans.last.hasTrailingSpace = false;
        spansTarget.putIfAbsent(key, () => extractedSpans);
        final joined = extractedSpans
            .map((s) => s.displayText)
            .join()
            .replaceAll(RegExp(r' +'), ' ')
            .trim();
        if (joined.isNotEmpty) {
          textTarget.putIfAbsent(key, () => joined);
          continue;
        }
      }

      final extracted = _extractPlainElementText(child);
      if (extracted.isNotEmpty) {
        textTarget.putIfAbsent(key, () => extracted);
      }
    }
  }

  void _collectSimpleSpans(XmlNode parent, List<_RawTtmlSpan> out) {
    final nodes = parent.children.toList();
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is XmlText) {
        if (node.value.isNotEmpty &&
            node.value.trim().isEmpty &&
            out.isNotEmpty &&
            nodes
                .skip(i + 1)
                .any((n) => n is XmlElement && n.name.local == 'span')) {
          out.last.hasTrailingSpace = true;
        }
        continue;
      }

      if (node is! XmlElement || node.name.local != 'span') {
        continue;
      }

      final hasChildSpans = node.children.whereType<XmlElement>().any(
        (e) => e.name.local == 'span',
      );
      if (hasChildSpans) {
        _collectSimpleSpans(node, out);
        continue;
      }

      final rawText = node.innerText;
      if (rawText.trim().isEmpty) {
        continue;
      }

      final trimmedLeft = rawText.trimLeft();
      final hadTrailingSpace =
          trimmedLeft.isNotEmpty && trimmedLeft != trimmedLeft.trimRight();
      final cleanText = trimmedLeft.trimRight();
      final sBegin = _parseBeginMs(node);
      final sEnd = _parseEndMs(node, beginMs: sBegin);

      out.add(
        _RawTtmlSpan(
          text: cleanText,
          startMs: sBegin,
          endMs: sEnd,
          hasTrailingSpace: hadTrailingSpace,
          isBackgroundVocal: false,
        ),
      );
    }
  }

  void _collectParagraphs(
    XmlElement element, {
    required List<_PendingTtmlLine> rawLines,
    required List<String> agents,
    required Map<String, String> translationsByKey,
    required Map<String, String> transliterationsByKey,
    required Map<String, List<_RawTtmlSpan>> transliterationSpansByKey,
    required String? inheritedAgentId,
    required bool inheritedBg,
  }) {
    final currentAgent = _attr(element, 'agent') ?? inheritedAgentId;
    final role = _attr(element, 'role');
    final isBg = inheritedBg || role == 'x-bg';

    if (element.name.local == 'p') {
      if (currentAgent != null &&
          currentAgent.isNotEmpty &&
          !agents.contains(currentAgent)) {
        agents.add(currentAgent);
      }

      final key = _attr(element, 'key') ?? _attr(element, 'id');
      final pBegin = _parseBeginMs(element);
      final pEnd = _parseEndMs(element, beginMs: pBegin);

      // 独立した <p ttm:role="x-translation"> / <p ttm:role="x-roman"> が直前行に紐付くケース
      if (role == 'x-translation' ||
          role == 'x-roman' ||
          role == 'x-translit') {
        final inlineText = _extractPlainElementText(element);
        if (inlineText.isNotEmpty && rawLines.isNotEmpty) {
          final prev = rawLines.last;
          if (role == 'x-translation') {
            prev.translation ??= inlineText;
          } else {
            prev.transliteration ??= inlineText;
          }
        }
        return;
      }

      final mainSpans = <_RawTtmlSpan>[];
      final bgSpans = <_RawTtmlSpan>[];
      final bufferTextParts = <String>[];
      String? inlineTranslation;
      String? inlineTransliteration;

      void walkParagraphNodes(XmlNode parent, {required bool inBg}) {
        final nodes = parent.children.toList();
        for (var i = 0; i < nodes.length; i++) {
          final node = nodes[i];
          if (node is XmlText) {
            final raw = node.value;
            if (raw.isEmpty) {
              continue;
            }
            if (raw.trim().isEmpty) {
              // span 間の空白は前スパンの末尾スペースとして保持する（先頭・末尾インデントは除外）
              final hasPrevSpan = inBg
                  ? bgSpans.isNotEmpty
                  : mainSpans.isNotEmpty;
              final hasNextElement = nodes
                  .skip(i + 1)
                  .any((n) => n is XmlElement && n.name.local == 'span');
              if (hasPrevSpan && hasNextElement) {
                if (inBg) {
                  bgSpans.last.hasTrailingSpace = true;
                } else {
                  mainSpans.last.hasTrailingSpace = true;
                  bufferTextParts.add(' ');
                }
              }
            } else {
              final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ');
              if (!inBg) {
                bufferTextParts.add(cleaned);
              }
            }
            continue;
          }

          if (node is! XmlElement || node.name.local != 'span') {
            continue;
          }

          final spanRole = _attr(node, 'role');
          if (spanRole == 'x-translation') {
            final t = _extractPlainElementText(node);
            if (t.isNotEmpty) {
              inlineTranslation = inlineTranslation == null
                  ? t
                  : '$inlineTranslation $t';
            }
            continue;
          }
          if (spanRole == 'x-roman' || spanRole == 'x-translit') {
            final t = _extractPlainElementText(node);
            if (t.isNotEmpty) {
              inlineTransliteration = inlineTransliteration == null
                  ? t
                  : '$inlineTransliteration $t';
            }
            continue;
          }

          final spanInBg = inBg || spanRole == 'x-bg';
          final hasChildSpans = node.children.whereType<XmlElement>().any(
            (e) => e.name.local == 'span',
          );
          if (hasChildSpans) {
            walkParagraphNodes(node, inBg: spanInBg);
            continue;
          }

          final spanRawText = node.innerText;
          if (spanRawText.trim().isEmpty) {
            continue;
          }

          final trimmedLeft = spanRawText.trimLeft();
          final hadTrailingSpace =
              trimmedLeft.isNotEmpty && trimmedLeft != trimmedLeft.trimRight();
          final cleanText = trimmedLeft.trimRight();

          final sBegin = _parseBeginMs(node);
          final sEnd = _parseEndMs(node, beginMs: sBegin);

          final spanEntry = _RawTtmlSpan(
            text: cleanText,
            startMs: sBegin,
            endMs: sEnd,
            hasTrailingSpace: hadTrailingSpace,
            isBackgroundVocal: spanInBg,
          );

          if (spanInBg) {
            bgSpans.add(spanEntry);
          } else {
            mainSpans.add(spanEntry);
            bufferTextParts.add(hadTrailingSpace ? '$cleanText ' : cleanText);
          }
        }
      }

      walkParagraphNodes(element, inBg: isBg);

      if (mainSpans.isNotEmpty) {
        mainSpans.last.hasTrailingSpace = false;
      }
      if (bgSpans.isNotEmpty) {
        bgSpans.last.hasTrailingSpace = false;
      }

      final lineText = mainSpans.isNotEmpty
          ? mainSpans.map((s) => s.displayText).join().trim()
          : (bufferTextParts.isNotEmpty
                ? bufferTextParts.join().replaceAll(RegExp(r'\s+'), ' ').trim()
                : bgSpans.map((s) => s.displayText).join().trim());

      if (lineText.isEmpty && mainSpans.isEmpty && bgSpans.isEmpty) {
        return;
      }

      int? derivedStart = pBegin;
      if (derivedStart == null && mainSpans.isNotEmpty) {
        derivedStart = mainSpans.first.startMs;
      }
      if (derivedStart == null && bgSpans.isNotEmpty) {
        derivedStart = bgSpans.first.startMs;
      }

      final hasTiming = derivedStart != null;
      final translation =
          inlineTranslation ?? (key != null ? translationsByKey[key] : null);
      final transliteration =
          inlineTransliteration ??
          (key != null ? transliterationsByKey[key] : null);

      final transliterationSpans = key != null
          ? (transliterationSpansByKey[key] ?? const <_RawTtmlSpan>[])
          : const <_RawTtmlSpan>[];

      rawLines.add(
        _PendingTtmlLine(
          startMs: derivedStart ?? 0,
          endMs: pEnd,
          hasTiming: hasTiming,
          spans: mainSpans,
          backgroundVocals: bgSpans,
          text: lineText,
          agentId: currentAgent,
          isBackgroundVocal: isBg && mainSpans.isEmpty && bgSpans.isNotEmpty,
          translation: translation,
          transliteration: transliteration,
          transliterationSpans: transliterationSpans,
        ),
      );
      return;
    }

    for (final child in element.children.whereType<XmlElement>()) {
      _collectParagraphs(
        child,
        rawLines: rawLines,
        agents: agents,
        translationsByKey: translationsByKey,
        transliterationsByKey: transliterationsByKey,
        transliterationSpansByKey: transliterationSpansByKey,
        inheritedAgentId: currentAgent,
        inheritedBg: isBg,
      );
    }
  }

  List<LyricsSpan> _finalizeSpanTimings(
    List<_RawTtmlSpan> rawSpans, {
    required int lineStartMs,
    required int lineEndMs,
  }) {
    if (rawSpans.isEmpty) {
      return const [];
    }
    // 単語・音節タイミングを少なくとも1つ持つ場合のみスパンを生成
    final hasAnyTimedSpan = rawSpans.any((s) => s.startMs != null);
    if (!hasAnyTimedSpan) {
      return const [];
    }

    final result = <LyricsSpan>[];
    for (var i = 0; i < rawSpans.length; i++) {
      final current = rawSpans[i];
      final startMs =
          current.startMs ??
          (result.isNotEmpty ? result.last.endMs : lineStartMs);

      int? nextStart;
      for (var j = i + 1; j < rawSpans.length; j++) {
        if (rawSpans[j].startMs != null) {
          nextStart = rawSpans[j].startMs;
          break;
        }
      }

      var endMs = current.endMs ?? nextStart ?? lineEndMs;
      if (endMs < startMs) {
        endMs = startMs;
      }

      result.add(
        LyricsSpan(
          text: current.text,
          startMs: startMs,
          endMs: endMs,
          hasTrailingSpace: current.hasTrailingSpace,
          isBackgroundVocal: current.isBackgroundVocal,
        ),
      );
    }
    return result;
  }

  String _extractPlainElementText(XmlElement element) {
    final childSpans = element.children
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'span')
        .toList();
    if (childSpans.isEmpty) {
      return element.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    final buffer = StringBuffer();
    final nodes = element.children.toList();
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is XmlText) {
        if (node.value.trim().isEmpty) {
          if (buffer.isNotEmpty &&
              nodes.skip(i + 1).any((n) => n is XmlElement)) {
            buffer.write(' ');
          }
        } else {
          buffer.write(node.value.replaceAll(RegExp(r'\s+'), ' '));
        }
      } else if (node is XmlElement && node.name.local == 'span') {
        buffer.write(node.innerText);
      }
    }
    return buffer.toString().replaceAll(RegExp(r' +'), ' ').trim();
  }

  int? _parseBeginMs(XmlElement element) {
    final raw = _attr(element, 'begin');
    if (raw == null) {
      return null;
    }
    return parseTimestampMs(raw);
  }

  int? _parseEndMs(XmlElement element, {required int? beginMs}) {
    final rawEnd = _attr(element, 'end');
    if (rawEnd != null) {
      return parseTimestampMs(rawEnd);
    }
    final rawDur = _attr(element, 'dur');
    if (rawDur != null && beginMs != null) {
      final durMs = parseTimestampMs(rawDur);
      if (durMs != null) {
        return beginMs + durMs;
      }
    }
    return null;
  }

  String? _attr(XmlElement element, String localName) {
    for (final attr in element.attributes) {
      if (attr.name.local == localName) {
        return attr.value;
      }
    }
    return null;
  }
}

class _RawTtmlSpan {
  _RawTtmlSpan({
    required this.text,
    required this.startMs,
    required this.endMs,
    required this.hasTrailingSpace,
    required this.isBackgroundVocal,
  });

  final String text;
  final int? startMs;
  final int? endMs;
  bool hasTrailingSpace;
  final bool isBackgroundVocal;

  String get displayText => hasTrailingSpace ? '$text ' : text;
}

class _PendingTtmlLine {
  _PendingTtmlLine({
    required this.startMs,
    required this.endMs,
    required this.hasTiming,
    required this.spans,
    required this.backgroundVocals,
    required this.text,
    required this.agentId,
    required this.isBackgroundVocal,
    required this.translation,
    required this.transliteration,
    required this.transliterationSpans,
  });

  final int startMs;
  final int? endMs;
  final bool hasTiming;
  final List<_RawTtmlSpan> spans;
  final List<_RawTtmlSpan> backgroundVocals;
  final String text;
  final String? agentId;
  final bool isBackgroundVocal;
  String? translation;
  String? transliteration;
  final List<_RawTtmlSpan> transliterationSpans;
}
