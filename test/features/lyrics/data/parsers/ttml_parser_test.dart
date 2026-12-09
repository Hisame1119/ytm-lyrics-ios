import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/parsers/ttml_parser.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_time_utils.dart';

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

    test('parses 1-digit minute timestamps, Japanese phrase spaces, overlap spans, and interlude gap', () {
      const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    itunes:timing="Word"
    xml:lang="ja">
  <head>
    <metadata>
      <ttm:agent type="person" xml:id="v1"/>
      <iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal">
        <translations>
          <translation type="replacement" xml:lang="en">
            <text for="L1">Morning light shines on</text>
            <text for="L2">Quiet wind blows by</text>
          </translation>
        </translations>
        <transliterations>
          <transliteration xml:lang="ja-Latn">
            <text for="L1"><span begin="0:00.829" end="0:01.200">a</span><span begin="0:01.200" end="0:01.800">sa</span> <span begin="0:01.800" end="0:02.400">hi</span><span begin="0:02.350" end="0:03.100">ka</span><span begin="0:03.100" end="0:04.000">ri</span></text>
          </transliteration>
        </transliterations>
      </iTunesMetadata>
    </metadata>
  </head>
  <body dur="1:20.000">
    <div begin="0:00.829" end="0:59.084">
      <p begin="0:00.829" end="0:04.000" itunes:key="L1" ttm:agent="v1">
        <span begin="0:00.829" end="0:01.200">あ</span><span begin="0:01.200" end="0:01.800">さ</span> <span begin="0:01.800" end="0:02.400">ひ</span><span begin="0:02.350" end="0:03.100">か</span><span begin="0:03.100" end="0:04.000">り</span>
      </p>
      <p begin="0:19.000" end="0:23.000" itunes:key="L2" ttm:agent="v1">
        <span begin="0:19.000" end="0:20.500">しずか</span> <span begin="0:20.500" end="0:23.000">な風</span>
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

      final first = doc.lines[0];
      expect(first.startMs, 829);
      expect(first.endMs, 4000);
      expect(first.text, 'あさ ひかり');
      expect(first.spans.length, 5);
      expect(first.spans[1].hasTrailingSpace, isTrue);
      expect(first.spans[2].endMs, 2400);
      expect(first.spans[3].startMs, 2350);
      expect(first.translation, 'Morning light shines on');
      expect(first.transliteration, 'asa hikari');
      expect(first.hasTransliterationTiming, isTrue);
      expect(first.transliterationSpans.length, 5);
      expect(first.transliterationSpans[0].text, 'a');
      expect(first.transliterationSpans[1].text, 'sa');
      expect(first.transliterationSpans[1].hasTrailingSpace, isTrue);
      expect(first.transliterationSpans[2].text, 'hi');
      expect(first.transliterationSpans[2].startMs, 1800);
      expect(first.transliterationSpans[2].endMs, 2400);
      expect(first.transliterationSpans[3].startMs, 2350);
      expect(first.transliterationSpans[4].endMs, 4000);

      final second = doc.lines[1];
      expect(second.startMs, 19000);
      expect(second.text, 'しずか な風');
      expect(second.translation, 'Quiet wind blows by');

      final gap = findActiveGap(doc.lines, 11500);
      expect(gap, isNotNull);
      expect(gap!.afterLineIndex, 0);
      expect(gap.durationMs, 15000);
      expect(gap.progress, closeTo(0.5, 0.001));
    });

    test('preserves multi-language <translations>, skips identical text, and resolves preferred language', () {
      const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    xml:lang="ko">
  <head>
    <metadata>
      <iTunesMetadata>
        <translations>
          <translation type="subtitle" xml:lang="en-US">
            <text for="L1">Super shy</text>
            <text for="L2">English line</text>
          </translation>
          <translation type="subtitle" xml:lang="ja">
            <text for="L1">とても恥ずかしい</text>
            <text for="L2">日本語訳</text>
          </translation>
          <translation type="subtitle" xml:lang="zh-Hans">
            <text for="L1">超级害羞</text>
            <text for="L2">中文翻译</text>
          </translation>
        </translations>
      </iTunesMetadata>
    </metadata>
  </head>
  <body>
    <div>
      <p begin="00:01.000" end="00:04.000" itunes:key="L1">
        <span begin="00:01.000" end="00:04.000">Super shy</span>
      </p>
      <p begin="00:05.000" end="00:08.000" itunes:key="L2">
        <span begin="00:05.000" end="00:08.000">원곡 가사</span>
      </p>
    </div>
  </body>
</tt>
''';

      final doc = parser.parse(
        ttml,
        query: baseQuery,
        source: LyricsProviderType.betterLyricsCompat,
      );

      expect(doc.sourceLanguage, 'ko');
      expect(doc.hasEmbeddedTranslations, isTrue);
      expect(doc.availableTranslationLanguages, ['en-us', 'ja', 'zh-hans']);

      // zh-CN resolves zh-Hans via Chinese script alias
      final zhDoc = doc.resolveEmbeddedTranslations('zh-CN');
      expect(zhDoc.lines[0].translation, '超级害羞');
      expect(zhDoc.lines[1].translation, '中文翻译');

      // en resolves en-US via primary subtag, and skips identical 'Super shy'
      final enDoc = doc.resolveEmbeddedTranslations('en');
      expect(enDoc.lines[0].translation, isNull);
      expect(enDoc.lines[1].translation, 'English line');

      // ja resolves exact match
      final jaDoc = doc.resolveEmbeddedTranslations('ja');
      expect(jaDoc.lines[0].translation, 'とても恥ずかしい');
      expect(jaDoc.lines[1].translation, '日本語訳');

      // Same sourceLanguage (ko) with no ko translation does not fall back to foreign (ja/en)
      final koDoc = doc.resolveEmbeddedTranslations('ko');
      expect(koDoc.lines[0].translation, isNull);
      expect(koDoc.lines[1].translation, isNull);
    });

    test('keeps Japanese lyrics clean of foreign embedded translations when ja is requested', () {
      const jaTtml = '''
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    xml:lang="ja">
  <head>
    <metadata>
      <iTunesMetadata>
        <translations>
          <translation type="subtitle" xml:lang="en">
            <text for="L1">Into the light</text>
          </translation>
          <translation type="subtitle" xml:lang="ko">
            <text for="L1">빛 속으로</text>
          </translation>
        </translations>
      </iTunesMetadata>
    </metadata>
  </head>
  <body>
    <div>
      <p begin="00:01.000" end="00:04.000" itunes:key="L1">
        <span begin="00:01.000" end="00:04.000">光の中へ</span>
      </p>
    </div>
  </body>
</tt>
''';

      final doc = parser.parse(
        jaTtml,
        query: baseQuery,
        source: LyricsProviderType.unison,
      );

      expect(
        doc.resolveEmbeddedTranslations('ja').lines[0].translation,
        isNull,
      );
      expect(
        doc.resolveEmbeddedTranslations('ko').lines[0].translation,
        '빛 속으로',
      );
      expect(
        doc.resolveEmbeddedTranslations('en').lines[0].translation,
        'Into the light',
      );
    });

    test('keeps inline x-translation spans separate by xml:lang and matches sibling p translations with #for', () {
      const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    xml:lang="ja">
  <body>
    <div>
      <p begin="00:01.000" end="00:04.000" itunes:key="L1">
        <span begin="00:01.000" end="00:04.000">光の中へ</span>
        <span ttm:role="x-translation" xml:lang="en">Into the light</span>
        <span ttm:role="x-translation" xml:lang="ko">빛 속으로</span>
      </p>
      <p begin="00:05.000" end="00:08.000" itunes:key="L2">次の夜へ</p>
      <p ttm:role="x-translation" for="#L2" xml:lang="en">Into the next night</p>
      <p ttm:role="x-translation" for="#L2" xml:lang="zh-Hans">前往下一个夜晚</p>
    </div>
  </body>
</tt>
''';

      final doc = parser.parse(
        ttml,
        query: baseQuery,
        source: LyricsProviderType.unison,
      );

      expect(doc.lines.length, 2);
      expect(doc.lines[0].translationsByLang, {
        'en': 'Into the light',
        'ko': '빛 속으로',
      });
      expect(doc.lines[1].translationsByLang, {
        'en': 'Into the next night',
        'zh-hans': '前往下一个夜晚',
      });

      final koResolved = doc.resolveEmbeddedTranslations('ko');
      expect(koResolved.lines[0].translation, '빛 속으로');

      final zhResolved = doc.resolveEmbeddedTranslations('zh-CN');
      expect(zhResolved.lines[1].translation, '前往下一个夜晚');
    });
  });
}
