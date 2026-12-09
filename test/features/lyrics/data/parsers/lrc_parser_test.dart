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

    test('merges interleaved and appended same-timestamp bilingual LRC lines with positive duration', () {
      const interleaved = '''
[00:10.00]Silver moon above
[00:10.00]銀の月が空に
[00:15.00]Dancing through the dark
[00:15.00]闇の中を踊る
''';
      final interleavedDoc = parser.parse(
        interleaved,
        query: query,
        source: LyricsProviderType.lrclib,
      );
      expect(interleavedDoc.lines.length, 2);
      expect(interleavedDoc.lines[0].text, 'Silver moon above');
      expect(interleavedDoc.lines[0].translation, '銀の月が空に');
      expect(interleavedDoc.lines[0].endMs, 15000);
      expect(interleavedDoc.lines[1].text, 'Dancing through the dark');
      expect(interleavedDoc.lines[1].translation, '闇の中を踊る');

      const appended = '''
[00:10.00]Silver moon above
[00:15.00]Dancing through the dark
[00:10.00]銀の月が空に
[00:15.00]闇の中を踊る
''';
      final appendedDoc = parser.parse(
        appended,
        query: query,
        source: LyricsProviderType.lrclib,
      );
      expect(appendedDoc.lines.length, 2);
      expect(appendedDoc.lines[0].text, 'Silver moon above');
      expect(appendedDoc.lines[0].translation, '銀の月が空に');
      expect(appendedDoc.lines[0].endMs, 15000);
      expect(appendedDoc.lines[1].text, 'Dancing through the dark');
      expect(appendedDoc.lines[1].translation, '闇の中を踊る');
    });

    test('does not falsely merge credit header lines at [00:00.00] as translations', () {
      const lrcWithCredits = '''
[00:00.00]Artist - Song Lyrics
[00:00.00]Synced by CuratorName
[00:02.00]First actual lyric line
''';
      final doc = parser.parse(
        lrcWithCredits,
        query: query,
        source: LyricsProviderType.lrclib,
      );
      expect(doc.lines.length, 3);
      expect(doc.lines[0].text, 'Artist - Song Lyrics');
      expect(doc.lines[0].translation, isNull);
      expect(doc.lines[1].text, 'Synced by CuratorName');
      expect(doc.lines[1].translation, isNull);
      expect(doc.lines[2].text, 'First actual lyric line');
    });

    test(
      'stores multi-language 3-line same-timestamp LRC translations by script',
      () {
        const trilingual = '''
[00:05.00]Starlight
[00:05.00]星明かり
[00:05.00]별빛
[00:10.00]Sunrise
[00:10.00]日の出
[00:10.00]일출
''';
        final doc = parser.parse(
          trilingual,
          query: query,
          source: LyricsProviderType.lrclib,
        );
        expect(doc.lines.length, 2);
        expect(doc.lines[0].translationsByLang, {'ja': '星明かり', 'ko': '별빛'});
        expect(
          doc.resolveEmbeddedTranslations('ko').lines[0].translation,
          '별빛',
        );
        expect(
          doc.resolveEmbeddedTranslations('ja').lines[1].translation,
          '日の出',
        );
      },
    );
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

    test('preserves word-synced spans while attaching same-timestamp translation line', () {
      const bilingualEnhanced = '''
[00:01.00] <00:01.00>Silver <00:01.80>rain<00:02.60>
[00:01.00] 銀色の雨
[00:04.00] <00:04.00>Falling <00:04.80>down<00:05.50>
[00:04.00] 降り注ぐ
''';
      final doc = parser.parse(
        bilingualEnhanced,
        query: query,
        source: LyricsProviderType.lrclib,
      );
      expect(doc.syncLevel, LyricsSyncLevel.syllable);
      expect(doc.lines.length, 2);
      expect(doc.lines[0].text, 'Silver rain');
      expect(doc.lines[0].spans.length, 2);
      expect(doc.lines[0].translation, '銀色の雨');
      expect(doc.lines[1].text, 'Falling down');
      expect(doc.lines[1].translation, '降り注ぐ');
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
