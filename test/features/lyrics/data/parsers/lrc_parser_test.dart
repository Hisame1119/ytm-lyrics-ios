import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/parsers/enhanced_lrc_parser.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/parsers/lrc_parser.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/parsers/lyrics_parser_dispatcher.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';

void main() {
  const query = LyricsQuery(
    videoId: 'vid_lrc',
    title: 'Fallback Title',
    artist: 'Fallback Artist',
  );

  group('LrcParser', () {
    const parser = LrcParser();

    test('expands multiple timestamps, parses metadata offset, and sorts', () {
      const lrc = '''
[ti:Starlight Echo]
[ar:Haruka]
[offset:-250]
[00:05.00][00:25.00]Chorus line repeats
[00:01.50]Opening line
[00:10.00]
''';

      final doc = parser.parse(
        lrc,
        query: query,
        source: LyricsProviderType.lrclib,
      );

      expect(doc.title, 'Starlight Echo');
      expect(doc.artist, 'Haruka');
      expect(doc.defaultOffsetMs, -250);
      expect(doc.syncLevel, LyricsSyncLevel.line);
      expect(doc.lines.length, 3);

      expect(doc.lines[0].text, 'Opening line');
      expect(doc.lines[0].startMs, 1500);
      expect(doc.lines[0].endMs, 5000);

      expect(doc.lines[1].text, 'Chorus line repeats');
      expect(doc.lines[1].startMs, 5000);
      // 空タイムスタンプ [00:10.00] で直前行終了時刻が確定する
      expect(doc.lines[1].endMs, 10000);

      expect(doc.lines[2].text, 'Chorus line repeats');
      expect(doc.lines[2].startMs, 25000);
    });
  });

  group('EnhancedLrcParser', () {
    const parser = EnhancedLrcParser();

    test('parses word and CJK syllable timing with explicit end marker', () {
      const enhanced = '''
[00:01.00] <00:01.00>Silver <00:01.80>rain<00:02.60>
[00:04.00] <00:04.00>静<00:04.40>か<00:04.80>に<00:05.50>
''';

      final doc = parser.parse(
        enhanced,
        query: query,
        source: LyricsProviderType.lrclib,
      );

      expect(doc.syncLevel, LyricsSyncLevel.syllable);
      expect(doc.lines.length, 2);

      final first = doc.lines[0];
      expect(first.text, 'Silver rain');
      expect(first.endMs, 2600);
      expect(first.spans.length, 2);
      expect(first.spans[0].text, 'Silver');
      expect(first.spans[0].hasTrailingSpace, isTrue);
      expect(first.spans[0].startMs, 1000);
      expect(first.spans[0].endMs, 1800);
      expect(first.spans[1].text, 'rain');
      expect(first.spans[1].endMs, 2600);

      final second = doc.lines[1];
      expect(second.text, '静かに');
      expect(second.spans.length, 3);
      expect(second.spans[0].hasTrailingSpace, isFalse);
      expect(second.spans[2].endMs, 5500);
    });
  });

  group('LyricsParserDispatcher', () {
    const dispatcher = LyricsParserDispatcher();

    test('auto-detects TTML, Enhanced LRC, standard LRC, and plain text', () {
      final ttmlDoc = dispatcher.parse(
        rawLyrics: '<tt xmlns="http://www.w3.org/ns/ttml"><body><div><p begin="00:01.000"><span begin="00:01.000" end="00:02.000">Hi</span></p></div></body></tt>',
        query: query,
        source: LyricsProviderType.unison,
      );
      expect(ttmlDoc.syncLevel, LyricsSyncLevel.syllable);

      final enhancedDoc = dispatcher.parse(
        rawLyrics: '[00:01.00] <00:01.00>Hello <00:01.50>world',
        query: query,
        source: LyricsProviderType.lrclib,
      );
      expect(enhancedDoc.syncLevel, LyricsSyncLevel.syllable);

      final lrcDoc = dispatcher.parse(
        rawLyrics: '[00:02.00] Just a line',
        query: query,
        source: LyricsProviderType.lrclib,
      );
      expect(lrcDoc.syncLevel, LyricsSyncLevel.line);

      final plainDoc = dispatcher.parse(
        rawLyrics: 'Line one\nLine two',
        query: query,
        source: LyricsProviderType.ytmOfficial,
      );
      expect(plainDoc.syncLevel, LyricsSyncLevel.plain);
      expect(plainDoc.lines.length, 2);
    });
  });
}
