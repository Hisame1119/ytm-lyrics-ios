import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../../ytm/domain/ytm_models.dart';
import '../domain/player_models.dart';
import 'audio_backend.dart';

/// iOS / Android ネイティブ再生用の [AudioBackend]。
///
/// `just_audio` (`AVPlayer` / `ExoPlayer`)、`audio_service`（ロック画面・コントロールセンター）、
/// `audio_session`（割り込み・イヤホン切断ハンドリング）を統合する。
class NativeAudioBackend implements AudioBackend {
  NativeAudioBackend();

  static Future<_YtmAudioServiceHandler>? _sharedHandlerFuture;

  final _stateController = StreamController<AudioBackendState>.broadcast();
  final _positionController = StreamController<int>.broadcast();
  final _completedController = StreamController<void>.broadcast();
  final _skipNextController = StreamController<void>.broadcast();
  final _skipPrevController = StreamController<void>.broadcast();

  _YtmAudioServiceHandler? _handler;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerException>? _errorSub;
  StreamSubscription<void>? _skipNextSub;
  StreamSubscription<void>? _skipPrevSub;

  int _expectedDurationMs = 0;
  int _durationMs = 0;
  int _positionMs = 0;
  bool _disposed = false;
  bool _completedEmittedForTrack = false;

  Future<_YtmAudioServiceHandler> _ensureHandler() async {
    final existing = _handler;
    if (existing != null) {
      return existing;
    }

    _sharedHandlerFuture ??= _initSharedHandler();
    final handler = await _sharedHandlerFuture!;
    if (_disposed) {
      return handler;
    }
    _handler = handler;
    _bindHandlerStreams(handler);
    return handler;
  }

  static Future<_YtmAudioServiceHandler> _initSharedHandler() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {
      // シミュレータ等でセッション構成が省略された場合も再生継続を試みる
    }

    return AudioService.init(
      builder: () => _YtmAudioServiceHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'dev.hisame.ytm_lyrics_ios.audio',
        androidNotificationChannelName: 'YTM Lyrics 再生',
        androidNotificationOngoing: true,
      ),
    );
  }

  void _bindHandlerStreams(_YtmAudioServiceHandler handler) {
    _playerStateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _errorSub?.cancel();
    _skipNextSub?.cancel();
    _skipPrevSub?.cancel();

    _playerStateSub = handler.player.playerStateStream.listen((state) {
      if (_disposed) return;
      final processing = state.processingState;
      final status = switch (processing) {
        ProcessingState.idle => PlayerPlaybackStatus.idle,
        ProcessingState.loading ||
        ProcessingState.buffering => PlayerPlaybackStatus.loading,
        ProcessingState.completed => PlayerPlaybackStatus.completed,
        ProcessingState.ready =>
          state.playing
              ? PlayerPlaybackStatus.playing
              : PlayerPlaybackStatus.paused,
      };
      if (!_stateController.isClosed) {
        _stateController.add(
          AudioBackendState(status: status, durationMs: _durationMs),
        );
      }
      if (processing == ProcessingState.completed) {
        if (!_completedEmittedForTrack && !_completedController.isClosed) {
          _completedEmittedForTrack = true;
          _completedController.add(null);
        }
      } else {
        _completedEmittedForTrack = false;
      }
    });

    _positionSub = handler.player.positionStream.listen((pos) {
      if (_disposed) return;
      _positionMs = pos.inMilliseconds;
      if (!_positionController.isClosed) {
        _positionController.add(_positionMs);
      }
    });

    _durationSub = handler.player.durationStream.listen((dur) {
      if (_disposed || dur == null) return;
      _durationMs = reconcileDurationMs(
        expectedMs: _expectedDurationMs,
        reportedMs: dur.inMilliseconds,
      );
      final processing = handler.player.processingState;
      final status = processing == ProcessingState.ready
          ? (handler.player.playing
                ? PlayerPlaybackStatus.playing
                : PlayerPlaybackStatus.paused)
          : PlayerPlaybackStatus.loading;
      if (!_stateController.isClosed) {
        _stateController.add(
          AudioBackendState(status: status, durationMs: _durationMs),
        );
      }
    });

    _errorSub = handler.player.errorStream.listen((err) {
      if (_disposed || _stateController.isClosed) return;
      _stateController.add(
        AudioBackendState(
          status: PlayerPlaybackStatus.error,
          durationMs: _durationMs,
          errorMessage: err.message ?? 'ネイティブ再生エラー (code ${err.code})',
        ),
      );
    });

    _skipNextSub = handler.skipNextStream.listen((_) {
      if (!_disposed && !_skipNextController.isClosed) {
        _skipNextController.add(null);
      }
    });

    _skipPrevSub = handler.skipPrevStream.listen((_) {
      if (!_disposed && !_skipPrevController.isClosed) {
        _skipPrevController.add(null);
      }
    });
  }

  @override
  Stream<AudioBackendState> get stateStream => _stateController.stream;

  @override
  Stream<int> get positionMsStream => _positionController.stream;

  @override
  Stream<void> get completedStream => _completedController.stream;

  @override
  Stream<void> get skipToNextRequestedStream => _skipNextController.stream;

  @override
  Stream<void> get skipToPreviousRequestedStream => _skipPrevController.stream;

  @override
  int get currentPositionMs =>
      _handler?.player.position.inMilliseconds ?? _positionMs;

  @override
  Future<void> setAudioSource({
    required String url,
    required YtmTrack track,
    Map<String, String> headers = const {},
    int initialPositionMs = 0,
    String? fallbackUrl,
  }) async {
    if (_disposed) return;
    _completedEmittedForTrack = false;
    _expectedDurationMs = (track.durationSeconds ?? 0) * 1000;
    _durationMs = _expectedDurationMs;
    _positionMs = initialPositionMs;
    if (!_stateController.isClosed) {
      _stateController.add(
        AudioBackendState(
          status: PlayerPlaybackStatus.loading,
          durationMs: _durationMs,
        ),
      );
    }

    final handler = await _ensureHandler();
    if (_disposed) return;

    try {
      await handler.loadTrack(
        url: url,
        track: track,
        headers: headers,
        initialPositionMs: initialPositionMs,
      );
      _durationMs = reconcileDurationMs(
        expectedMs: _expectedDurationMs,
        reportedMs: handler.player.duration?.inMilliseconds ?? 0,
      );
      if (!_stateController.isClosed) {
        _stateController.add(
          AudioBackendState(
            status: handler.player.playing
                ? PlayerPlaybackStatus.playing
                : PlayerPlaybackStatus.paused,
            durationMs: _durationMs,
          ),
        );
      }
    } catch (err) {
      if (!_stateController.isClosed) {
        _stateController.add(
          AudioBackendState(
            status: PlayerPlaybackStatus.error,
            durationMs: _durationMs,
            errorMessage: err.toString(),
          ),
        );
      }
    }
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    final handler = await _ensureHandler();
    await handler.play();
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    final handler = _handler;
    if (handler != null) {
      await handler.pause();
    }
  }

  @override
  Future<void> seek(int positionMs) async {
    if (_disposed) return;
    final handler = _handler;
    if (handler != null) {
      await handler.seek(
        Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
      );
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    final handler = _handler;
    if (handler != null) {
      await handler.setUserVolume(volume);
    }
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    final handler = _handler;
    if (handler != null) {
      await handler.stop();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _playerStateSub?.cancel();
    await _positionSub?.cancel();
    await _durationSub?.cancel();
    await _errorSub?.cancel();
    await _skipNextSub?.cancel();
    await _skipPrevSub?.cancel();
    await _stateController.close();
    await _positionController.close();
    await _completedController.close();
    await _skipNextController.close();
    await _skipPrevController.close();
  }
}

class _YtmAudioServiceHandler extends BaseAudioHandler with SeekHandler {
  _YtmAudioServiceHandler() {
    player.playbackEventStream.map(_transformEvent).pipe(playbackState);
    player.durationStream.listen((duration) {
      final current = mediaItem.value;
      if (current != null && duration != null) {
        final reconciledMs = reconcileDurationMs(
          expectedMs: _expectedDurationMs,
          reportedMs: duration.inMilliseconds,
        );
        if (reconciledMs > 0) {
          final reconciledDur = Duration(milliseconds: reconciledMs);
          if (current.duration != reconciledDur) {
            mediaItem.add(current.copyWith(duration: reconciledDur));
          }
        }
      }
    });
    _bindAudioSessionEvents();
  }

  final AudioPlayer player = AudioPlayer();
  final _skipNextController = StreamController<void>.broadcast();
  final _skipPrevController = StreamController<void>.broadcast();
  int _expectedDurationMs = 0;
  double _userVolume = 0.85;
  bool _resumeAfterInterruption = false;

  Stream<void> get skipNextStream => _skipNextController.stream;
  Stream<void> get skipPrevStream => _skipPrevController.stream;

  Future<void> _bindAudioSessionEvents() async {
    try {
      final session = await AudioSession.instance;
      session.interruptionEventStream.listen((event) async {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              await player.setVolume((_userVolume * 0.35).clamp(0.0, 1.0));
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              _resumeAfterInterruption = player.playing;
              await pause();
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              await player.setVolume(_userVolume);
            case AudioInterruptionType.pause:
              if (_resumeAfterInterruption) {
                _resumeAfterInterruption = false;
                await play();
              }
            case AudioInterruptionType.unknown:
              _resumeAfterInterruption = false;
          }
        }
      });

      session.becomingNoisyEventStream.listen((_) async {
        await pause();
      });
    } catch (_) {
      // 無視
    }
  }

  Future<void> loadTrack({
    required String url,
    required YtmTrack track,
    required Map<String, String> headers,
    required int initialPositionMs,
  }) async {
    _expectedDurationMs = (track.durationSeconds ?? 0) * 1000;
    mediaItem.add(
      MediaItem(
        id: track.videoId.isEmpty ? url : track.videoId,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: track.durationSeconds != null
            ? Duration(seconds: track.durationSeconds!)
            : null,
        artUri: track.artworkUrl != null
            ? Uri.tryParse(track.artworkUrl!)
            : null,
      ),
    );

    final source = AudioSource.uri(
      Uri.parse(url),
      headers: headers.isEmpty ? null : headers,
    );
    await player.setAudioSource(
      source,
      initialPosition: initialPositionMs > 0
          ? Duration(milliseconds: initialPositionMs)
          : null,
    );
    await player.setVolume(_userVolume);
  }

  Future<void> setUserVolume(double volume) async {
    _userVolume = volume.clamp(0.0, 1.0);
    await player.setVolume(_userVolume);
  }

  @override
  Future<void> play() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}
    await player.play();
  }

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop();
  }

  @override
  Future<void> skipToNext() async {
    _skipNextController.add(null);
  }

  @override
  Future<void> skipToPrevious() async {
    _skipPrevController.add(null);
  }

  PlaybackState _transformEvent(PlaybackEvent event) {
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (player.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[player.processingState]!,
      playing: player.playing,
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      speed: player.speed,
      queueIndex: event.currentIndex,
    );
  }
}
