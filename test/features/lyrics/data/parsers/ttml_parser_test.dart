import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/parsers/ttml_parser.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';

void main() {
  const parser = TtmlParser();
  const baseQuery = LyricsQuery(
    videoId: 'vid_123',
    title: 'Sample Song',
    artist: 'Sample Artist',
  );

  group('TtmlParser', () {
    test(
      'parses English word spacing and Japanese syllables without spaces',
      () {
        const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
  <body>
    <div>
      <p begin="00:01.000" end="00:04.000">
        <span begin="00:01.000" end="00:02.000">Hello</span> <span begin="00:02.000" end="00:03.500">world</span>
      </p>
      <p begin="00:05.000" end="00:08.000">
        <span begin="00:05.000" end="00:05.600">夜</span><span begin="00:05.600" end="00:06.200">空</span><span begin="00:06.200" end="00:07.500">へ</span>
      </p>
    </div>
  </body>
</tt>
''';

        final doc = parser.parse(
          ttml,
          query: baseQuery,
          source: LyricsProviderType.unison,
        );

        expect(doc.syncLevel, LyricsSyncLevel.syllable);
        expect(doc.lines.length, 2);

        expect(doc.lines[0].text, 'Hello world');
        expect(doc.lines[0].spans.length, 2);
        expect(doc.lines[0].spans[0].hasTrailingSpace, isTrue);
        expect(doc.lines[0].spans[1].hasTrailingSpace, isFalse);

        expect(doc.lines[1].text, '夜空へ');
        expect(doc.lines[1].spans.length, 3);
        expect(doc.lines[1].spans[0].hasTrailingSpace, isFalse);
        expect(doc.lines[1].spans[1].hasTrailingSpace, isFalse);
      },
    );

    test('parses x-bg background vocals, ttm:agent duet, and translations', () {
      const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
  <head>
    <metadata>
      <ttm:agent type="person" xml:id="v1"/>
      <ttm:agent type="person" xml:id="v2"/>
      <iTunesMetadata>
        <translations>
          <translation lang="ja">
            <text for="L1">ネオンの海を越えて</text>
          </translation>
        </translations>
        <transliterations>
          <transliteration lang="ja-Latn">
            <text for="L2"><span>yoake</span> <span>made</span></text>
          </transliteration>
        </transliterations>
      </iTunesMetadata>
    </metadata>
  </head>
  <body>
    <div>
      <p begin="1.5s" dur="3.5s" ttm:agent="v1" itunes:key="L1">
        <span begin="1.5s" end="2.5s">Neon</span> <span begin="2.5s" end="4.0s">waves</span>
        <span ttm:role="x-bg">
          <span begin="3.8s" end="4.3s">(oh</span> <span begin="4.3s" end="4.9s">yeah)</span>
        </span>
      </p>
      <p begin="00:00:06.000" end="00:00:09.000" ttm:agent="v2" itunes:key="L2">
        <span begin="00:00:06.000" end="00:00:07.500">夜明け</span><span begin="00:00:07.500" end="00:00:09.000">まで</span>
        <span ttm:role="x-translation">Until the dawn</span>
      </p>
    </div>
  </body>
</tt>
''';

      final doc = parser.parse(
        ttml,
        query: baseQuery,
        source: LyricsProviderType.unison,
      );

      expect(doc.isDuet, isTrue);
      expect(doc.agents, ['v1', 'v2']);

      final line1 = doc.lines[0];
      expect(line1.startMs, 1500);
      expect(line1.endMs, 5000);
      expect(line1.agentId, 'v1');
      expect(line1.text, 'Neon waves');
      expect(line1.backgroundText, '(oh yeah)');
      expect(line1.backgroundVocals.length, 2);
      expect(line1.backgroundVocals[0].isBackgroundVocal, isTrue);
      expect(line1.translation, 'ネオンの海を越えて');

      final line2 = doc.lines[1];
      expect(line2.startMs, 6000);
      expect(line2.endMs, 9000);
      expect(line2.agentId, 'v2');
      expect(line2.text, '夜明けまで');
      expect(line2.transliteration, 'yoake made');
      expect(line2.translation, 'Until the dawn');
    });

    test('handles line-only TTML without span timestamps gracefully', () {
      const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml">
  <body>
    <div>
      <p begin="00:02.000">First line</p>
      <p begin="00:06.000" end="00:10.000">Second line</p>
    </div>
  </body>
</tt>
''';

      final doc = parser.parse(
        ttml,
        query: baseQuery,
        source: LyricsProviderType.betterLyricsCompat,
      );

      expect(doc.syncLevel, LyricsSyncLevel.line);
      expect(doc.lines.length, 2);
      expect(doc.lines[0].startMs, 2000);
      expect(doc.lines[0].endMs, 6000);
      expect(doc.lines[1].startMs, 6000);
      expect(doc.lines[1].endMs, 10000);
    });
  });
}
