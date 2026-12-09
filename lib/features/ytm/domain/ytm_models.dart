import '../../lyrics/domain/lyrics_models.dart';

/// YouTube Music の検索対象フィルタ。
enum YtmSearchFilter {
  all(label: 'すべて', params: null),
  songs(label: '曲', params: 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D'),
  videos(label: '動画', params: 'EgWKAQIQAWoKEAMQBBAJEAoQBQ%3D%3D'),
  albums(label: 'アルバム', params: 'EgWKAQIYAWoKEAMQBBAJEAoQBQ%3D%3D'),
  playlists(label: 'プレイリスト', params: 'EgeKAQQoAEABagoQAxAEEAkQCRAF');

  const YtmSearchFilter({required this.label, required this.params});

  final String label;
  final String? params;
}

/// YouTube Music の楽曲・アルバム・プレイリスト項目。
class YtmTrack {
  const YtmTrack({
    required this.videoId,
    required this.title,
    required this.artist,
    this.album,
    this.durationSeconds,
    this.artworkUrl,
    this.browseId,
    this.playlistId,
    this.subtitle,
  });

  factory YtmTrack.fromJson(Map<String, dynamic> json) {
    return YtmTrack(
      videoId: (json['videoId'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      artist: (json['artist'] as String? ?? '').trim(),
      album: json['album'] as String?,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
      artworkUrl: json['artworkUrl'] as String?,
      browseId: json['browseId'] as String?,
      playlistId: json['playlistId'] as String?,
      subtitle: json['subtitle'] as String?,
    );
  }

  final String videoId;
  final String title;
  final String artist;
  final String? album;
  final int? durationSeconds;
  final String? artworkUrl;
  final String? browseId;
  final String? playlistId;
  final String? subtitle;

  /// アルバムやプレイリスト等のコレクション参照項目かどうか。
  bool get isCollection => browseId?.isNotEmpty ?? false;

  /// 直接再生可能な単曲の videoId を持つか（コレクション項目は除外）。
  bool get isPlayable => !isCollection && videoId.isNotEmpty;

  /// 再生時間（例: "3:54"）の文字列表現。
  String? get formattedDuration {
    final sec = durationSeconds;
    if (sec == null || sec <= 0) {
      return null;
    }
    final hours = sec ~/ 3600;
    final minutes = (sec % 3600) ~/ 60;
    final seconds = sec % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  LyricsQuery toLyricsQuery() {
    return LyricsQuery(
      videoId: videoId,
      title: title,
      artist: artist,
      album: album,
      durationSeconds: durationSeconds,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'videoId': videoId,
      'title': title,
      'artist': artist,
      if (album != null) 'album': album,
      if (durationSeconds != null) 'durationSeconds': durationSeconds,
      if (artworkUrl != null) 'artworkUrl': artworkUrl,
      if (browseId != null) 'browseId': browseId,
      if (playlistId != null) 'playlistId': playlistId,
      if (subtitle != null) 'subtitle': subtitle,
    };
  }

  YtmTrack copyWith({
    String? videoId,
    String? title,
    String? artist,
    String? album,
    int? durationSeconds,
    String? artworkUrl,
    String? browseId,
    String? playlistId,
    String? subtitle,
  }) {
    return YtmTrack(
      videoId: videoId ?? this.videoId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      browseId: browseId ?? this.browseId,
      playlistId: playlistId ?? this.playlistId,
      subtitle: subtitle ?? this.subtitle,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is YtmTrack &&
          runtimeType == other.runtimeType &&
          videoId == other.videoId &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          durationSeconds == other.durationSeconds &&
          artworkUrl == other.artworkUrl &&
          browseId == other.browseId &&
          playlistId == other.playlistId &&
          subtitle == other.subtitle;

  @override
  int get hashCode => Object.hash(
    videoId,
    title,
    artist,
    album,
    durationSeconds,
    artworkUrl,
    browseId,
    playlistId,
    subtitle,
  );
}

/// Home / Explore / Related 画面を構成するシェルフ（棚）。
class YtmShelf {
  const YtmShelf({
    required this.title,
    required this.items,
    this.browseId,
    this.browseParams,
  });

  factory YtmShelf.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final parsedItems = <YtmTrack>[];
    if (rawItems is List) {
      for (final entry in rawItems) {
        if (entry is Map<String, dynamic>) {
          parsedItems.add(YtmTrack.fromJson(entry));
        } else if (entry is Map) {
          parsedItems.add(YtmTrack.fromJson(Map<String, dynamic>.from(entry)));
        }
      }
    }
    return YtmShelf(
      title: (json['title'] as String? ?? '').trim(),
      items: parsedItems,
      browseId: json['browseId'] as String?,
      browseParams: json['browseParams'] as String?,
    );
  }

  final String title;
  final List<YtmTrack> items;
  final String? browseId;
  final String? browseParams;

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'items': [for (final item in items) item.toJson()],
      if (browseId != null) 'browseId': browseId,
      if (browseParams != null) 'browseParams': browseParams,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is YtmShelf &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          browseId == other.browseId &&
          browseParams == other.browseParams &&
          _listEquals(items, other.items);

  @override
  int get hashCode =>
      Object.hash(title, browseId, browseParams, Object.hashAll(items));
}

/// `next` エンドポイントから得られるキューと周辺タブ参照。
class YtmWatchNextResult {
  const YtmWatchNextResult({
    required this.queue,
    this.lyricsBrowseId,
    this.relatedBrowseId,
    this.playlistId,
  });

  final List<YtmTrack> queue;
  final String? lyricsBrowseId;
  final String? relatedBrowseId;
  final String? playlistId;
}

/// `player` エンドポイントから解決された直接再生可能ストリーム。
class YtmStreamInfo {
  const YtmStreamInfo({
    required this.videoId,
    required this.url,
    required this.mimeType,
    required this.bitrate,
    this.durationSeconds,
    this.durationMs,
    this.hlsUrl,
    this.fallbackUrl,
    this.expiresAt,
    this.isHls = false,
    this.headers = const {},
  });

  final String videoId;
  final String url;
  final String mimeType;
  final int bitrate;
  final int? durationSeconds;
  final int? durationMs;
  final String? hlsUrl;
  final String? fallbackUrl;
  final DateTime? expiresAt;
  final bool isHls;
  final Map<String, String> headers;

  int get effectiveDurationMs => (durationMs != null && durationMs! > 0)
      ? durationMs!
      : ((durationSeconds ?? 0) > 0 ? durationSeconds! * 1000 : 0);

  bool get isExpired {
    final exp = expiresAt;
    if (exp == null) {
      return false;
    }
    return DateTime.now().isAfter(exp.subtract(const Duration(minutes: 1)));
  }
}

/// YouTube Music 公式歌詞の取得結果。
class YtmOfficialLyricsData {
  const YtmOfficialLyricsData({required this.text, this.sourceFooter});

  final String text;
  final String? sourceFooter;
}

/// サインイン中の YouTube Music アカウントプロフィール。
class YtmAccountInfo {
  const YtmAccountInfo({required this.name, this.handle, this.avatarUrl});

  final String name;
  final String? handle;
  final String? avatarUrl;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
