import '../../lyrics/data/providers/lyrics_repository.dart';
import '../../ytm/domain/ytm_models.dart';

/// リピート再生モード。
enum PlayerRepeatMode {
  off(label: 'リピートオフ'),
  all(label: '全曲リピート'),
  one(label: '1曲リピート');

  const PlayerRepeatMode({required this.label});

  final String label;

  PlayerRepeatMode next() {
    return switch (this) {
      PlayerRepeatMode.off => PlayerRepeatMode.all,
      PlayerRepeatMode.all => PlayerRepeatMode.one,
      PlayerRepeatMode.one => PlayerRepeatMode.off,
    };
  }
}

/// バックエンドの再生状態。
enum PlayerPlaybackStatus { idle, loading, playing, paused, completed, error }

/// バックエンド報告値と期待値（API メタデータ）から安全な総再生時間（ms）を決定する。
int reconcileDurationMs({required int expectedMs, required int reportedMs}) {
  if (reportedMs <= 0) {
    return expectedMs > 0 ? expectedMs : 0;
  }
  if (expectedMs <= 0) {
    return reportedMs;
  }
  final diffMs = (reportedMs - expectedMs).abs();
  final ratio = reportedMs / expectedMs;
  if (diffMs <= 5000 || (ratio >= 0.85 && ratio <= 1.15)) {
    return reportedMs;
  }
  return expectedMs;
}

/// オーディオバックエンドが通知するスナップショット状態。
class AudioBackendState {
  const AudioBackendState({
    required this.status,
    required this.durationMs,
    this.errorMessage,
  });

  final PlayerPlaybackStatus status;
  final int durationMs;
  final String? errorMessage;
}

/// 再生キュー・周辺情報・ライブラリ状態を保持するルート状態。
class PlayerQueueState {
  const PlayerQueueState({
    this.queue = const [],
    this.currentIndex = -1,
    this.shuffle = false,
    this.repeatMode = PlayerRepeatMode.off,
    this.status = PlayerPlaybackStatus.idle,
    this.isLoadingStream = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.volume = 0.85,
    this.errorMessage,
    this.relatedShelves = const [],
    this.isLoadingRelated = false,
    this.lyricsOutcome,
    this.isLoadingLyrics = false,
    this.likedVideoIds = const {},
    this.recentTracks = const [],
    this.searchHistory = const [],
  });

  final List<YtmTrack> queue;
  final int currentIndex;
  final bool shuffle;
  final PlayerRepeatMode repeatMode;
  final PlayerPlaybackStatus status;
  final bool isLoadingStream;
  final int positionMs;
  final int durationMs;
  final double volume;
  final String? errorMessage;
  final List<YtmShelf> relatedShelves;
  final bool isLoadingRelated;
  final LyricsFetchOutcome? lyricsOutcome;
  final bool isLoadingLyrics;
  final Set<String> likedVideoIds;
  final List<YtmTrack> recentTracks;
  final List<String> searchHistory;

  YtmTrack? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length)
      ? queue[currentIndex]
      : null;

  bool get isPlaying => status == PlayerPlaybackStatus.playing;

  bool get isCurrentLiked {
    final track = currentTrack;
    return track != null && likedVideoIds.contains(track.videoId);
  }

  bool get hasNext =>
      queue.isNotEmpty &&
      (repeatMode != PlayerRepeatMode.off ||
          shuffle ||
          currentIndex + 1 < queue.length);

  bool get hasPrevious => queue.isNotEmpty;

  PlayerQueueState copyWith({
    List<YtmTrack>? queue,
    int? currentIndex,
    bool? shuffle,
    PlayerRepeatMode? repeatMode,
    PlayerPlaybackStatus? status,
    bool? isLoadingStream,
    int? positionMs,
    int? durationMs,
    double? volume,
    String? errorMessage,
    bool clearErrorMessage = false,
    List<YtmShelf>? relatedShelves,
    bool? isLoadingRelated,
    LyricsFetchOutcome? lyricsOutcome,
    bool clearLyricsOutcome = false,
    bool? isLoadingLyrics,
    Set<String>? likedVideoIds,
    List<YtmTrack>? recentTracks,
    List<String>? searchHistory,
  }) {
    return PlayerQueueState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      shuffle: shuffle ?? this.shuffle,
      repeatMode: repeatMode ?? this.repeatMode,
      status: status ?? this.status,
      isLoadingStream: isLoadingStream ?? this.isLoadingStream,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      volume: volume ?? this.volume,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      relatedShelves: relatedShelves ?? this.relatedShelves,
      isLoadingRelated: isLoadingRelated ?? this.isLoadingRelated,
      lyricsOutcome: clearLyricsOutcome
          ? null
          : (lyricsOutcome ?? this.lyricsOutcome),
      isLoadingLyrics: isLoadingLyrics ?? this.isLoadingLyrics,
      likedVideoIds: likedVideoIds ?? this.likedVideoIds,
      recentTracks: recentTracks ?? this.recentTracks,
      searchHistory: searchHistory ?? this.searchHistory,
    );
  }
}
