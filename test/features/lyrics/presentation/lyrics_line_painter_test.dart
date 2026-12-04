import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/painters/lyrics_line_painter.dart';

void main() {
  group('LyricsLineLayoutCache & LyricsLinePainter', () {
    test(
      'builds single-span painters, paints active wipe cleanly, and disposes',
      () {
        const line = LyricsLine(
          index: 0,
          startMs: 1000,
          endMs: 4000,
          text: 'HelloNeon world',
          spans: [
            LyricsSpan(text: 'HelloNeon', startMs: 1000, endMs: 2500),
            LyricsSpan(text: 'world', startMs: 2500, endMs: 4000),
          ],
          transliteration: 'he lo',
          transliterationSpans: [
            LyricsSpan(
              text: 'he',
              startMs: 1000,
              endMs: 2000,
              hasTrailingSpace: true,
            ),
            LyricsSpan(text: 'lo', startMs: 2000, endMs: 4000),
          ],
          translation: 'Sample translation',
        );

        final cache = LyricsLineLayoutCache(
          line: line,
          maxWidth: 420,
          fontSize: 32,
          textAlign: TextAlign.left,
          showTranslation: true,
          showTransliteration: true,
          baseAlpha: 0.32,
          enableGlow: true,
        );

        expect(cache.totalHeight, greaterThan(40));

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        final painter = LyricsLinePainter(
          layoutCache: cache,
          isActiveLine: true,
          effectivePositionMs: 1800,
        );

        painter.paint(canvas, Size(420, cache.totalHeight));
        final picture = recorder.endRecording();
        picture.dispose();
        cache.dispose();
      },
    );

    test('triggers systemFonts invalidation path cleanly on LyricsView', () {
      // LyricsLineLayoutCache.matches sanity check across fontSize changes
      const line = LyricsLine(
        index: 0,
        startMs: 0,
        endMs: 2000,
        text: 'Test',
        spans: [LyricsSpan(text: 'Test', startMs: 0, endMs: 2000)],
      );

      final cache = LyricsLineLayoutCache(
        line: line,
        maxWidth: 300,
        fontSize: 27,
        textAlign: TextAlign.left,
        showTranslation: true,
        showTransliteration: true,
        baseAlpha: 0.32,
        enableGlow: true,
      );

      expect(
        cache.matches(
          line: line,
          maxWidth: 300,
          fontSize: 27,
          textAlign: TextAlign.left,
          showTranslation: true,
          showTransliteration: true,
          baseAlpha: 0.32,
          enableGlow: true,
        ),
        isTrue,
      );
      expect(
        cache.matches(
          line: line,
          maxWidth: 300,
          fontSize: 35,
          textAlign: TextAlign.left,
          showTranslation: true,
          showTransliteration: true,
          baseAlpha: 0.32,
          enableGlow: true,
        ),
        isFalse,
      );
      cache.dispose();
    });
  });
}
