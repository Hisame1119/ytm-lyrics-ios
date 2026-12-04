import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'local_audio_player.dart';

class _WebLocalAudioPlayer implements LocalAudioPlayer {
  _WebLocalAudioPlayer() {
    _audio = web.HTMLAudioElement()..preload = 'auto';

    _onLoadedMetadataJs = ((web.Event _) {
      final rawDur = _audio.duration;
      if (!rawDur.isNaN && rawDur.isFinite && rawDur > 0) {
        _durationMs = (rawDur * 1000).round();
        onMetadataLoaded?.call(_durationMs);
      }
    }).toJS;

    _onPlayJs = ((web.Event _) {
      onPlaybackStateChanged?.call(true);
    }).toJS;

    _onPauseJs = ((web.Event _) {
      onPlaybackStateChanged?.call(false);
    }).toJS;

    _onEndedJs = ((web.Event _) {
      onEnded?.call();
    }).toJS;

    _onErrorJs = ((web.Event _) {
      onError?.call('音声ファイルの読み込みまたは再生に失敗しました');
    }).toJS;

    _audio.addEventListener('loadedmetadata', _onLoadedMetadataJs);
    _audio.addEventListener('play', _onPlayJs);
    _audio.addEventListener('pause', _onPauseJs);
    _audio.addEventListener('ended', _onEndedJs);
    _audio.addEventListener('error', _onErrorJs);
  }

  late final web.HTMLAudioElement _audio;
  late final JSFunction _onLoadedMetadataJs;
  late final JSFunction _onPlayJs;
  late final JSFunction _onPauseJs;
  late final JSFunction _onEndedJs;
  late final JSFunction _onErrorJs;

  bool _isLoaded = false;
  bool _disposed = false;
  int _durationMs = 0;
  double _volume = 1.0;

  @override
  bool get isSupported => true;

  @override
  bool get isLoaded => _isLoaded;

  @override
  bool get isPlaying => _isLoaded && !_audio.paused;

  @override
  int get currentPositionMs {
    if (!_isLoaded) return 0;
    final t = _audio.currentTime;
    if (t.isNaN || !t.isFinite || t < 0) {
      return 0;
    }
    return (t * 1000).round();
  }

  @override
  int get durationMs => _durationMs;

  @override
  double get volume => _volume;

  @override
  void Function(int durationMs)? onMetadataLoaded;

  @override
  void Function(bool isPlaying)? onPlaybackStateChanged;

  @override
  void Function()? onEnded;

  @override
  void Function(String message)? onError;

  @override
  Future<void> loadUrl(String url) async {
    if (_disposed) return;
    _audio.pause();
    _durationMs = 0;
    _isLoaded = url.trim().isNotEmpty;
    _audio.src = url;
    _audio.volume = _volume;
    if (_isLoaded) {
      _audio.load();
    }
  }

  @override
  Future<bool> play() async {
    if (_disposed || !_isLoaded) {
      return false;
    }
    try {
      await _audio.play().toDart;
      return true;
    } catch (_) {
      // Chrome の自動再生ポリシーでブロックされた場合など
      return false;
    }
  }

  @override
  void pause() {
    if (_disposed || !_isLoaded) return;
    _audio.pause();
  }

  @override
  void seekToMs(int ms) {
    if (_disposed || !_isLoaded) return;
    final clampedMs = ms < 0 ? 0 : ms;
    _audio.currentTime = clampedMs / 1000.0;
  }

  @override
  void setLooping(bool looping) {
    if (_disposed) return;
    _audio.loop = looping;
  }

  @override
  void setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    if (_disposed) return;
    _audio.volume = _volume;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _isLoaded = false;
    _audio.pause();
    _audio.removeEventListener('loadedmetadata', _onLoadedMetadataJs);
    _audio.removeEventListener('play', _onPlayJs);
    _audio.removeEventListener('pause', _onPauseJs);
    _audio.removeEventListener('ended', _onEndedJs);
    _audio.removeEventListener('error', _onErrorJs);
    _audio.src = '';
  }
}

LocalAudioPlayer createLocalAudioPlayer() => _WebLocalAudioPlayer();
