import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/lyrics_models.dart';

/// 単語・音節矩形と TextPainter レイアウトを事前計算しキャッシュするモデル。
///
/// 毎フレームの `paint()` 内で `TextPainter.layout()` を実行せず、
/// 歌詞読込時および描画幅・設定変更時のみ再計算する。
class LyricsLineLayoutCache {
  LyricsLineLayoutCache({
    required this.line,
    required this.maxWidth,
    required this.fontSize,
    required this.textAlign,
    required this.showTranslation,
    required this.showTransliteration,
    required this.baseAlpha,
    required this.enableGlow,
  }) {
    _build();
  }

  final LyricsLine line;
  final double maxWidth;
  final double fontSize;
  final TextAlign textAlign;
  final bool showTranslation;
  final bool showTransliteration;
  final double baseAlpha;
  final bool enableGlow;

  late final TextPainter _mainDimPainter;
  late final TextPainter _mainLitPainter;
  late final List<_CachedSpanBoxes> _mainSpanBoxes;

  TextPainter? _bgDimPainter;
  TextPainter? _bgLitPainter;
  List<_CachedSpanBoxes> _bgSpanBoxes = const [];
  double _bgTopOffset = 0;

  TextPainter? _translitPainter;
  double _translitTopOffset = 0;

  TextPainter? _translationPainter;
  double _translationTopOffset = 0;

  late final double totalHeight;

  void _build() {
    final effectiveFontSize = line.isBackgroundVocal
        ? (fontSize * 0.80)
        : fontSize;
    final mainWeight = line.isBackgroundVocal
        ? FontWeight.w600
        : FontWeight.w700;

    final dimStyle = TextStyle(
      fontSize: effectiveFontSize,
      height: 1.24,
      fontWeight: mainWeight,
      letterSpacing: -0.2,
      color: Colors.white.withValues(alpha: baseAlpha),
    );

    final litStyle = TextStyle(
      fontSize: effectiveFontSize,
      height: 1.24,
      fontWeight: mainWeight,
      letterSpacing: -0.2,
      color: Colors.white,
      shadows: enableGlow
          ? [
              Shadow(
                color: Colors.white.withValues(alpha: 0.42),
                blurRadius: 14,
              ),
              Shadow(
                color: const Color(0xFF93C5FD).withValues(alpha: 0.28),
                blurRadius: 24,
              ),
            ]
          : null,
    );

    _mainDimPainter = TextPainter(
      text: TextSpan(text: line.text, style: dimStyle),
      textDirection: TextDirection.ltr,
      textAlign: textAlign,
    )..layout(maxWidth: maxWidth);

    _mainLitPainter = TextPainter(
      text: TextSpan(text: line.text, style: litStyle),
      textDirection: TextDirection.ltr,
      textAlign: textAlign,
    )..layout(maxWidth: maxWidth);

    _mainSpanBoxes = _computeSpanBoxes(_mainDimPainter, line.text, line.spans);

    var cursorY = _mainDimPainter.height;

    final bgText = line.backgroundText;
    if (bgText.isNotEmpty && !line.isBackgroundVocal) {
      cursorY += 6;
      _bgTopOffset = cursorY;
      final bgFontSize = fontSize * 0.72;
      _bgDimPainter = TextPainter(
        text: TextSpan(
          text: bgText,
          style: TextStyle(
            fontSize: bgFontSize,
            height: 1.25,
            fontWeight: FontWeight.w500,
            color: Colors.white.withValues(
              alpha: (baseAlpha * 0.82).clamp(0.16, 0.78),
            ),
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: textAlign,
      )..layout(maxWidth: maxWidth);

      _bgLitPainter = TextPainter(
        text: TextSpan(
          text: bgText,
          style: TextStyle(
            fontSize: bgFontSize,
            height: 1.25,
            fontWeight: FontWeight.w500,
            color: Colors.white.withValues(alpha: 0.90),
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: textAlign,
      )..layout(maxWidth: maxWidth);

      _bgSpanBoxes = _computeSpanBoxes(
        _bgDimPainter!,
        bgText,
        line.backgroundVocals,
      );
      cursorY += _bgDimPainter!.height;
    }

    if (showTransliteration &&
        line.transliteration != null &&
        line.transliteration!.trim().isNotEmpty) {
      cursorY += 5;
      _translitTopOffset = cursorY;
      _translitPainter = TextPainter(
        text: TextSpan(
          text: line.transliteration!.trim(),
          style: TextStyle(
            fontSize: fontSize * 0.56,
            height: 1.32,
            fontWeight: FontWeight.w500,
            color: const Color(0xFFBFDBFE).withValues(alpha: 0.80),
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: textAlign,
      )..layout(maxWidth: maxWidth);
      cursorY += _translitPainter!.height;
    }

    if (showTranslation &&
        line.translation != null &&
        line.translation!.trim().isNotEmpty) {
      cursorY += 4;
      _translationTopOffset = cursorY;
      _translationPainter = TextPainter(
        text: TextSpan(
          text: line.translation!.trim(),
          style: TextStyle(
            fontSize: fontSize * 0.58,
            height: 1.34,
            fontWeight: FontWeight.w400,
            color: Colors.white.withValues(alpha: 0.68),
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: textAlign,
      )..layout(maxWidth: maxWidth);
      cursorY += _translationPainter!.height;
    }

    totalHeight = cursorY;
  }

  List<_CachedSpanBoxes> _computeSpanBoxes(
    TextPainter painter,
    String fullText,
    List<LyricsSpan> spans,
  ) {
    if (spans.isEmpty || fullText.isEmpty) {
      return const [];
    }

    final result = <_CachedSpanBoxes>[];
    var searchStart = 0;

    for (final span in spans) {
      final token = span.text;
      if (token.isEmpty) {
        continue;
      }
      var idx = fullText.indexOf(token, searchStart);
      if (idx < 0) {
        idx = fullText.indexOf(token);
      }
      if (idx < 0) {
        continue;
      }
      final endIdx = (idx + token.length).clamp(0, fullText.length);
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: idx, extentOffset: endIdx),
      );
      if (boxes.isNotEmpty) {
        result.add(_CachedSpanBoxes(span: span, boxes: boxes));
      }
      searchStart = endIdx;
      if (span.hasTrailingSpace &&
          searchStart < fullText.length &&
          fullText[searchStart] == ' ') {
        searchStart++;
      }
    }

    return result;
  }

  bool matches({
    required LyricsLine line,
    required double maxWidth,
    required double fontSize,
    required TextAlign textAlign,
    required bool showTranslation,
    required bool showTransliteration,
    required double baseAlpha,
    required bool enableGlow,
  }) {
    return this.line == line &&
        (this.maxWidth - maxWidth).abs() < 0.5 &&
        this.fontSize == fontSize &&
        this.textAlign == textAlign &&
        this.showTranslation == showTranslation &&
        this.showTransliteration == showTransliteration &&
        this.baseAlpha == baseAlpha &&
        this.enableGlow == enableGlow;
  }

  void dispose() {
    _mainDimPainter.dispose();
    _mainLitPainter.dispose();
    _bgDimPainter?.dispose();
    _bgLitPainter?.dispose();
    _translitPainter?.dispose();
    _translationPainter?.dispose();
  }
}

class _CachedSpanBoxes {
  const _CachedSpanBoxes({required this.span, required this.boxes});

  final LyricsSpan span;
  final List<ui.TextBox> boxes;
}

/// 事前レイアウト済みキャッシュを用いて 60/120fps のカラオケスウィープを描画する CustomPainter。
class LyricsLinePainter extends CustomPainter {
  LyricsLinePainter({
    required this.layoutCache,
    required this.isActiveLine,
    required this.effectivePositionMs,
    this.positionMsListenable,
    this.offsetMs = 0,
  }) : super(repaint: positionMsListenable);

  final LyricsLineLayoutCache layoutCache;
  final bool isActiveLine;
  final int effectivePositionMs;
  final ValueListenable<int>? positionMsListenable;
  final int offsetMs;

  @override
  void paint(Canvas canvas, Size size) {
    final currentEffectiveMs = positionMsListenable != null
        ? positionMsListenable!.value + offsetMs
        : effectivePositionMs;

    final line = layoutCache.line;
    final alignOffsetX = _alignmentOffsetX(
      size.width,
      layoutCache._mainDimPainter.width,
    );

    if (!isActiveLine) {
      layoutCache._mainDimPainter.paint(canvas, Offset(alignOffsetX, 0));
    } else if (!line.hasWordTiming) {
      layoutCache._mainLitPainter.paint(canvas, Offset(alignOffsetX, 0));
    } else {
      layoutCache._mainDimPainter.paint(canvas, Offset(alignOffsetX, 0));
      _paintSweptSpans(
        canvas: canvas,
        litPainter: layoutCache._mainLitPainter,
        spanBoxes: layoutCache._mainSpanBoxes,
        origin: Offset(alignOffsetX, 0),
        effectiveMs: currentEffectiveMs,
      );
    }

    if (layoutCache._bgDimPainter != null) {
      final bgOrigin = Offset(
        _alignmentOffsetX(size.width, layoutCache._bgDimPainter!.width),
        layoutCache._bgTopOffset,
      );
      if (!isActiveLine || layoutCache._bgSpanBoxes.isEmpty) {
        final painter = isActiveLine && layoutCache._bgLitPainter != null
            ? layoutCache._bgLitPainter!
            : layoutCache._bgDimPainter!;
        painter.paint(canvas, bgOrigin);
      } else {
        layoutCache._bgDimPainter!.paint(canvas, bgOrigin);
        _paintSweptSpans(
          canvas: canvas,
          litPainter: layoutCache._bgLitPainter!,
          spanBoxes: layoutCache._bgSpanBoxes,
          origin: bgOrigin,
          effectiveMs: currentEffectiveMs,
        );
      }
    }

    if (layoutCache._translitPainter != null) {
      final x = _alignmentOffsetX(
        size.width,
        layoutCache._translitPainter!.width,
      );
      layoutCache._translitPainter!.paint(
        canvas,
        Offset(x, layoutCache._translitTopOffset),
      );
    }

    if (layoutCache._translationPainter != null) {
      final x = _alignmentOffsetX(
        size.width,
        layoutCache._translationPainter!.width,
      );
      layoutCache._translationPainter!.paint(
        canvas,
        Offset(x, layoutCache._translationTopOffset),
      );
    }
  }

  void _paintSweptSpans({
    required Canvas canvas,
    required TextPainter litPainter,
    required List<_CachedSpanBoxes> spanBoxes,
    required Offset origin,
    required int effectiveMs,
  }) {
    for (final entry in spanBoxes) {
      final span = entry.span;
      final duration = span.endMs - span.startMs;
      final double progress;
      if (effectiveMs >= span.endMs ||
          (duration <= 0 && effectiveMs >= span.startMs)) {
        progress = 1.0;
      } else if (effectiveMs <= span.startMs || duration <= 0) {
        progress = 0.0;
      } else {
        progress = ((effectiveMs - span.startMs) / duration).clamp(0.0, 1.0);
      }

      if (progress <= 0.0) {
        continue;
      }

      // 歌唱中にわずかに文字を浮き上がらせて生きた歌声を表現する
      final liftY = progress >= 1.0
          ? -0.6
          : (-1.2 * (1.0 - (2 * progress - 1).abs()));

      for (final box in entry.boxes) {
        final rect = box.toRect().shift(origin);
        final clipRight = rect.left + rect.width * progress + 1.5;
        canvas.save();
        canvas.clipRect(
          Rect.fromLTRB(
            rect.left - 2.0,
            rect.top - 4.0,
            clipRight,
            rect.bottom + 4.0,
          ),
        );
        litPainter.paint(canvas, Offset(origin.dx, origin.dy + liftY));
        canvas.restore();
      }
    }
  }

  double _alignmentOffsetX(double availableWidth, double painterWidth) {
    if (layoutCache.textAlign == TextAlign.right) {
      return (availableWidth - painterWidth).clamp(0.0, availableWidth);
    }
    if (layoutCache.textAlign == TextAlign.center) {
      return ((availableWidth - painterWidth) * 0.5).clamp(0.0, availableWidth);
    }
    return 0.0;
  }

  @override
  bool shouldRepaint(covariant LyricsLinePainter oldDelegate) {
    return oldDelegate.layoutCache != layoutCache ||
        oldDelegate.isActiveLine != isActiveLine ||
        oldDelegate.offsetMs != offsetMs ||
        oldDelegate.positionMsListenable != positionMsListenable ||
        (isActiveLine &&
            oldDelegate.effectivePositionMs != effectivePositionMs);
  }
}
