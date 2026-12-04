import 'local_audio_player_stub.dart'
    if (dart.library.js_interop) 'local_audio_player_web.dart'
    as impl;

/// ローカル検証用の音声プレイヤー抽象インターフェース。
///
/// Web（Chrome）上では `HTMLAudioElement` で `.opus` 等を再生し、
/// 非 Web 環境では安全な No-op スタブとして振る舞う。
abstract interface class LocalAudioPlayer {
  bool get isSupported;
  bool get isLoaded;
  bool get isPlaying;
  int get currentPositionMs;
  int get durationMs;
  double get volume;

  void Function(int durationMs)? onMetadataLoaded;
  void Function(bool isPlaying)? onPlaybackStateChanged;
  void Function()? onEnded;
  void Function(String message)? onError;

  Future<void> loadUrl(String url);
  Future<bool> play();
  void pause();
  void seekToMs(int ms);
  void setLooping(bool looping);
  void setVolume(double volume);
  void dispose();
}

LocalAudioPlayer createLocalAudioPlayer() => impl.createLocalAudioPlayer();
