import 'dart:ui';

import '../../domain/lyrics_models.dart';
import '../parsers/lyrics_parser_dispatcher.dart';

/// Phase 1 プレイグラウンド用のオリジナルデモ楽曲カタログ。
class SampleDemoTrack {
  const SampleDemoTrack({
    required this.id,
    required this.label,
    required this.query,
    required this.durationMs,
    required this.palette,
    required this.rawLyrics,
    required this.formatHint,
    required this.source,
    this.attribution,
    this.confidence,
    this.isInstrumental = false,
  });

  final String id;
  final String label;
  final LyricsQuery query;
  final int durationMs;
  final List<Color> palette;
  final String rawLyrics;
  final String formatHint;
  final LyricsProviderType source;
  final LyricsAttribution? attribution;
  final String? confidence;
  final bool isInstrumental;

  LyricsDocument buildDocument([
    LyricsParserDispatcher dispatcher = const LyricsParserDispatcher(),
  ]) {
    if (isInstrumental) {
      return LyricsDocument(
        videoId: query.videoId,
        title: query.title,
        artist: query.artist,
        album: query.album,
        syncLevel: LyricsSyncLevel.instrumental,
        lines: const [],
        source: source,
        attribution: attribution,
        confidence: confidence,
      );
    }

    return dispatcher.parse(
      rawLyrics: rawLyrics,
      query: query,
      source: source,
      formatHint: formatHint,
      attribution: attribution,
      confidence: confidence,
    );
  }
}

class SampleLyricsData {
  SampleLyricsData._();

  static final List<SampleDemoTrack> tracks = [
    const SampleDemoTrack(
      id: 'demo-ttml-richsync',
      label: 'TTML RichSync (日英デュエット・BG)',
      query: LyricsQuery(
        videoId: 'demo_neon_horizon',
        title: 'Midnight Neon Horizon',
        artist: 'Aoi & Sora (Demo)',
        album: 'Phase 1 Soundcheck',
        durationSeconds: 32,
      ),
      durationMs: 32000,
      palette: [Color(0xFF1E3A8A), Color(0xFF9333EA), Color(0xFF0F766E)],
      source: LyricsProviderType.unison,
      confidence: 'high',
      attribution: LyricsAttribution(
        providerName: 'Unison',
        providerUrl: 'https://unison.betterlyrics.org/',
        songPageUrl: 'https://unison.betterlyrics.org/',
        submitterDisplayName: 'HisameCurator',
        submitterKeyId: 'demo-curator',
      ),
      formatHint: 'ttml',
      rawLyrics: _sampleRichTtml,
    ),
    const SampleDemoTrack(
      id: 'demo-enhanced-lrc',
      label: '拡張 LRC (単語同期)',
      query: LyricsQuery(
        videoId: 'demo_silver_rain',
        title: 'Silver Rain Reflections',
        artist: 'City Light Quartet (Demo)',
        album: 'Midnight Sessions',
        durationSeconds: 26,
      ),
      durationMs: 26000,
      palette: [Color(0xFF0F172A), Color(0xFF0284C7), Color(0xFF4F46E5)],
      source: LyricsProviderType.betterLyricsCompat,
      formatHint: 'lrc',
      rawLyrics: _sampleEnhancedLrc,
    ),
    const SampleDemoTrack(
      id: 'demo-standard-lrc',
      label: '通常 LRC (行同期・間奏あり)',
      query: LyricsQuery(
        videoId: 'demo_starlight_echoes',
        title: 'Starlight Echoes',
        artist: 'Haruka Sky (Demo)',
        album: 'Acoustic Sketch',
        durationSeconds: 30,
      ),
      durationMs: 30000,
      palette: [Color(0xFF7C2D12), Color(0xFFBE185D), Color(0xFF312E81)],
      source: LyricsProviderType.lrclib,
      attribution: LyricsAttribution(
        providerName: 'LRCLIB',
        providerUrl: 'https://lrclib.net/',
      ),
      formatHint: 'lrc',
      rawLyrics: _sampleStandardLrc,
    ),
    const SampleDemoTrack(
      id: 'demo-instrumental',
      label: 'Instrumental (歌唱なし)',
      query: LyricsQuery(
        videoId: 'demo_ambient_overture',
        title: 'Ambient Shader Overture',
        artist: 'Impeller Ensemble (Demo)',
        album: 'Pure Signals',
        durationSeconds: 20,
      ),
      durationMs: 20000,
      palette: [Color(0xFF064E3B), Color(0xFF1D4ED8), Color(0xFF3B0764)],
      source: LyricsProviderType.lrclib,
      attribution: LyricsAttribution(
        providerName: 'LRCLIB',
        providerUrl: 'https://lrclib.net/',
      ),
      formatHint: 'plain',
      rawLyrics: '',
      isInstrumental: true,
    ),
  ];

  static const String _sampleRichTtml = '''
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    itunes:timing="Word">
  <head>
    <metadata>
      <ttm:agent type="person" xml:id="v1"/>
      <ttm:agent type="person" xml:id="v2"/>
      <iTunesMetadata>
        <translations>
          <translation lang="ja">
            <text for="L1">ネオンの海を駆け抜けて 僕らはずっと光っていた</text>
            <text for="L3">終わらないリズムを聴きながら 今夜が明けていく</text>
          </translation>
        </translations>
        <transliterations>
          <transliteration lang="ja-Latn">
            <text for="L2">yoake made odoru mirai no beat ni nosete</text>
            <text for="L4">hikari ga michiru kono basho de</text>
          </transliteration>
        </transliterations>
      </iTunesMetadata>
    </metadata>
  </head>
  <body>
    <div>
      <p begin="00:01.000" end="00:05.600" ttm:agent="v1" itunes:key="L1">
        <span begin="00:01.000" end="00:01.800">Running</span> <span begin="00:01.800" end="00:02.450">through</span> <span begin="00:02.450" end="00:03.100">the</span> <span begin="00:03.100" end="00:04.200">neon</span> <span begin="00:04.200" end="00:05.400">tide</span>
        <span ttm:role="x-bg">
          <span begin="00:04.600" end="00:05.200">(neon</span> <span begin="00:05.200" end="00:05.800">tide)</span>
        </span>
      </p>
      <p begin="00:06.000" end="00:11.000" ttm:agent="v1" itunes:key="L2">
        <span begin="00:06.000" end="00:06.700">夜</span><span begin="00:06.700" end="00:07.300">明</span><span begin="00:07.300" end="00:07.900">け</span><span begin="00:07.900" end="00:08.400">ま</span><span begin="00:08.400" end="00:09.100">で</span><span begin="00:09.100" end="00:09.800">踊</span><span begin="00:09.800" end="00:10.900">る</span>
      </p>
      <p begin="00:16.500" end="00:22.000" ttm:agent="v2" itunes:key="L3">
        <span begin="00:16.500" end="00:17.400">Every</span> <span begin="00:17.400" end="00:18.300">echo</span> <span begin="00:18.300" end="00:19.200">turns</span> <span begin="00:19.200" end="00:20.000">to</span> <span begin="00:20.000" end="00:21.400">gold</span>
        <span ttm:role="x-bg">
          <span begin="00:20.400" end="00:21.100">(turns</span> <span begin="00:21.100" end="00:21.900">to</span> <span begin="00:21.900" end="00:22.500">gold)</span>
        </span>
      </p>
      <p begin="00:23.000" end="00:28.500" ttm:agent="v2" itunes:key="L4">
        <span begin="00:23.000" end="00:23.800">光</span><span begin="00:23.800" end="00:24.500">が</span><span begin="00:24.500" end="00:25.400">満</span><span begin="00:25.400" end="00:26.200">ち</span><span begin="00:26.200" end="00:27.000">る</span><span begin="00:27.000" end="00:28.300">場所へ</span>
      </p>
    </div>
  </body>
</tt>
''';

  static const String _sampleEnhancedLrc = '''
[ti:Silver Rain Reflections]
[ar:City Light Quartet]
[00:01.00] <00:01.00>Silver <00:01.80>rain <00:02.60>is <00:03.20>falling <00:04.30>slow<00:05.40>
[00:06.20] <00:06.20>Painting <00:07.10>shadows <00:08.10>on <00:08.70>the <00:09.30>street<00:10.50>
[00:11.40] <00:11.40>静<00:12.00>か<00:12.60>な<00:13.20>風<00:13.90>に<00:14.60>揺<00:15.30>れ<00:16.00>て<00:17.20>
[00:18.00] <00:18.00>Tonight <00:19.00>we <00:19.60>find <00:20.40>our <00:21.30>melody<00:23.50>
''';

  static const String _sampleStandardLrc = '''
[ti:Starlight Echoes]
[ar:Haruka Sky]
[00:01.50][00:21.50]Look up at the quiet sky tonight
[00:06.00]Every constellation starts to shine
[00:10.50]Carry every promise on the breeze
[00:14.00]
[00:25.50]Far beyond the fading city lights
''';
}
