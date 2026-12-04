/// 歌詞データの同期精度レベル。
enum LyricsSyncLevel {
  syllable(priority: 4, label: '単語・音節同期'),
  line(priority: 3, label: '行同期'),
  plain(priority: 2, label: 'プレーン'),
  instrumental(priority: 1, label: 'インストゥルメンタル'),
  none(priority: 0, label: '歌詞なし');

  const LyricsSyncLevel({required this.priority, required this.label});

  /// プロバイダ間の品質比較に用いる優先度（大きいほど高精度）。
  final int priority;

  /// UI 表示用のラベル。
  final String label;

  /// 時間同期情報を持つかどうか。
  bool get isSynced => this == syllable || this == line;
}

/// 歌詞の取得元プロバイダ種別。
enum LyricsProviderType {
  unison(displayName: 'Unison'),
  betterLyricsCompat(displayName: 'Better Lyrics'),
  lrclib(displayName: 'LRCLIB'),
  ytmOfficial(displayName: 'YouTube Music'),
  sample(displayName: 'Sample');

  const LyricsProviderType({required this.displayName});

  final String displayName;
}

/// 歌詞データの帰属表示・クレジット情報。
class LyricsAttribution {
  const LyricsAttribution({
    required this.providerName,
    required this.providerUrl,
    this.songPageUrl,
    this.submitterDisplayName,
    this.submitterKeyId,
  });

  final String providerName;
  final String providerUrl;
  final String? songPageUrl;
  final String? submitterDisplayName;
  final String? submitterKeyId;

  bool get isUnison => providerName.toLowerCase() == 'unison';

  /// Unison キュレータープロフィール URL。
  String? get submitterProfileUrl {
    final key = submitterKeyId?.trim();
    if (key == null || key.isEmpty) {
      return null;
    }
    return 'https://unison.betterlyrics.org/curator/$key';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsAttribution &&
          runtimeType == other.runtimeType &&
          providerName == other.providerName &&
          providerUrl == other.providerUrl &&
          songPageUrl == other.songPageUrl &&
          submitterDisplayName == other.submitterDisplayName &&
          submitterKeyId == other.submitterKeyId;

  @override
  int get hashCode => Object.hash(
    providerName,
    providerUrl,
    songPageUrl,
    submitterDisplayName,
    submitterKeyId,
  );
}

/// 単語または音節単位の同期スパン。
class LyricsSpan {
  const LyricsSpan({
    required this.text,
    required this.startMs,
    required this.endMs,
    this.hasTrailingSpace = false,
    this.isBackgroundVocal = false,
  });

  final String text;
  final int startMs;
  final int endMs;
  final bool hasTrailingSpace;
  final bool isBackgroundVocal;

  String get displayText => hasTrailingSpace ? '$text ' : text;

  LyricsSpan copyWith({
    String? text,
    int? startMs,
    int? endMs,
    bool? hasTrailingSpace,
    bool? isBackgroundVocal,
  }) {
    return LyricsSpan(
      text: text ?? this.text,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      hasTrailingSpace: hasTrailingSpace ?? this.hasTrailingSpace,
      isBackgroundVocal: isBackgroundVocal ?? this.isBackgroundVocal,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsSpan &&
          runtimeType == other.runtimeType &&
          text == other.text &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          hasTrailingSpace == other.hasTrailingSpace &&
          isBackgroundVocal == other.isBackgroundVocal;

  @override
  int get hashCode =>
      Object.hash(text, startMs, endMs, hasTrailingSpace, isBackgroundVocal);
}

/// 正規化された 1 行分の歌詞モデル。
class LyricsLine {
  const LyricsLine({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.spans,
    required this.text,
    this.agentId,
    this.isBackgroundVocal = false,
    this.backgroundVocals = const [],
    this.translation,
    this.transliteration,
    this.transliterationSpans = const [],
  });

  final int index;
  final int startMs;
  final int endMs;
  final List<LyricsSpan> spans;
  final String text;
  final String? agentId;
  final bool isBackgroundVocal;
  final List<LyricsSpan> backgroundVocals;
  final String? translation;
  final String? transliteration;
  final List<LyricsSpan> transliterationSpans;

  bool get hasWordTiming => spans.isNotEmpty;

  bool get hasTransliterationTiming => transliterationSpans.isNotEmpty;

  String get backgroundText {
    if (backgroundVocals.isEmpty) {
      return '';
    }
    return backgroundVocals.map((s) => s.displayText).join().trim();
  }

  LyricsLine copyWith({
    int? index,
    int? startMs,
    int? endMs,
    List<LyricsSpan>? spans,
    String? text,
    String? agentId,
    bool? isBackgroundVocal,
    List<LyricsSpan>? backgroundVocals,
    String? translation,
    String? transliteration,
    List<LyricsSpan>? transliterationSpans,
  }) {
    return LyricsLine(
      index: index ?? this.index,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      spans: spans ?? this.spans,
      text: text ?? this.text,
      agentId: agentId ?? this.agentId,
      isBackgroundVocal: isBackgroundVocal ?? this.isBackgroundVocal,
      backgroundVocals: backgroundVocals ?? this.backgroundVocals,
      translation: translation ?? this.translation,
      transliteration: transliteration ?? this.transliteration,
      transliterationSpans: transliterationSpans ?? this.transliterationSpans,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsLine &&
          runtimeType == other.runtimeType &&
          index == other.index &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          _listEquals(spans, other.spans) &&
          text == other.text &&
          agentId == other.agentId &&
          isBackgroundVocal == other.isBackgroundVocal &&
          _listEquals(backgroundVocals, other.backgroundVocals) &&
          translation == other.translation &&
          transliteration == other.transliteration &&
          _listEquals(transliterationSpans, other.transliterationSpans);

  @override
  int get hashCode => Object.hash(
    index,
    startMs,
    endMs,
    Object.hashAll(spans),
    text,
    agentId,
    isBackgroundVocal,
    Object.hashAll(backgroundVocals),
    translation,
    transliteration,
    Object.hashAll(transliterationSpans),
  );
}

/// プロバイダ非依存の正規化歌詞ドキュメント。
class LyricsDocument {
  const LyricsDocument({
    required this.videoId,
    required this.title,
    required this.artist,
    this.album,
    required this.syncLevel,
    required this.lines,
    this.agents = const [],
    required this.source,
    this.attribution,
    this.confidence,
    this.defaultOffsetMs = 0,
  });

  final String videoId;
  final String title;
  final String artist;
  final String? album;
  final LyricsSyncLevel syncLevel;
  final List<LyricsLine> lines;
  final List<String> agents;
  final LyricsProviderType source;
  final LyricsAttribution? attribution;
  final String? confidence;
  final int defaultOffsetMs;

  bool get isDuet => agents.length > 1;

  int get totalDurationMs {
    if (lines.isEmpty) {
      return 0;
    }
    var maxEnd = 0;
    for (final line in lines) {
      if (line.endMs > maxEnd) {
        maxEnd = line.endMs;
      }
      if (line.startMs > maxEnd) {
        maxEnd = line.startMs;
      }
    }
    return maxEnd;
  }

  LyricsDocument copyWith({
    String? videoId,
    String? title,
    String? artist,
    String? album,
    LyricsSyncLevel? syncLevel,
    List<LyricsLine>? lines,
    List<String>? agents,
    LyricsProviderType? source,
    LyricsAttribution? attribution,
    String? confidence,
    int? defaultOffsetMs,
  }) {
    return LyricsDocument(
      videoId: videoId ?? this.videoId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      syncLevel: syncLevel ?? this.syncLevel,
      lines: lines ?? this.lines,
      agents: agents ?? this.agents,
      source: source ?? this.source,
      attribution: attribution ?? this.attribution,
      confidence: confidence ?? this.confidence,
      defaultOffsetMs: defaultOffsetMs ?? this.defaultOffsetMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsDocument &&
          runtimeType == other.runtimeType &&
          videoId == other.videoId &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          syncLevel == other.syncLevel &&
          _listEquals(lines, other.lines) &&
          _listEquals(agents, other.agents) &&
          source == other.source &&
          attribution == other.attribution &&
          confidence == other.confidence &&
          defaultOffsetMs == other.defaultOffsetMs;

  @override
  int get hashCode => Object.hash(
    videoId,
    title,
    artist,
    album,
    syncLevel,
    Object.hashAll(lines),
    Object.hashAll(agents),
    source,
    attribution,
    confidence,
    defaultOffsetMs,
  );
}

/// 歌詞取得リクエスト用クエリ。
class LyricsQuery {
  const LyricsQuery({
    required this.videoId,
    required this.title,
    required this.artist,
    this.album,
    this.durationSeconds,
  });

  final String videoId;
  final String title;
  final String artist;
  final String? album;
  final int? durationSeconds;

  String get storageKey {
    final trimmedId = videoId.trim();
    if (trimmedId.isNotEmpty) {
      return trimmedId;
    }
    return '${artist.trim().toLowerCase()}::${title.trim().toLowerCase()}';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsQuery &&
          runtimeType == other.runtimeType &&
          videoId == other.videoId &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          durationSeconds == other.durationSeconds;

  @override
  int get hashCode =>
      Object.hash(videoId, title, artist, album, durationSeconds);
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}
