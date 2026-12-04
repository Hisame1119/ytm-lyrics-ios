import 'local_demo_loader_stub.dart'
    if (dart.library.js_interop) 'local_demo_loader_web.dart'
    as impl;

/// `web/local_demo/manifest.json` のメタデータ定義。
class LocalDemoManifest {
  const LocalDemoManifest({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.audioPath,
    required this.lyricsPath,
    this.format = 'ttml',
    this.fallbackAudioPath,
    this.coverPath,
  });

  final String videoId;
  final String title;
  final String artist;
  final String audioPath;
  final String lyricsPath;
  final String format;
  final String? fallbackAudioPath;
  final String? coverPath;

  factory LocalDemoManifest.fromJson(Map<String, dynamic> json) {
    final title = _requireString(json, 'title');
    final artist = _requireString(json, 'artist');
    final audioPath = _requireString(json, 'audioPath');
    final lyricsPath = _requireString(json, 'lyricsPath');

    final rawVideoId = (json['videoId'] as String?)?.trim();
    final rawFormat = (json['format'] as String?)?.trim();
    final rawFallback = (json['fallbackAudioPath'] as String?)?.trim();
    final rawCover = (json['coverPath'] as String?)?.trim();

    return LocalDemoManifest(
      videoId: (rawVideoId != null && rawVideoId.isNotEmpty)
          ? rawVideoId
          : 'local_demo',
      title: title,
      artist: artist,
      audioPath: audioPath,
      lyricsPath: lyricsPath,
      format: (rawFormat != null && rawFormat.isNotEmpty) ? rawFormat : 'ttml',
      fallbackAudioPath: (rawFallback != null && rawFallback.isNotEmpty)
          ? rawFallback
          : null,
      coverPath: (rawCover != null && rawCover.isNotEmpty) ? rawCover : null,
    );
  }

  static String _requireString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Missing or empty manifest field: $key');
    }
    return value.trim();
  }
}

/// 読み込み済みのローカル専用デモ。
class LoadedLocalDemo {
  const LoadedLocalDemo({required this.manifest, required this.rawLyrics});

  final LocalDemoManifest manifest;
  final String rawLyrics;
}

/// ファイルピッカーで選択されたローカルファイル。
class PickedLocalFile {
  const PickedLocalFile({
    required this.fileName,
    this.objectUrl,
    this.textContent,
  });

  final String fileName;
  final String? objectUrl;
  final String? textContent;
}

Future<LoadedLocalDemo?> loadBundledLocalDemo() => impl.loadBundledLocalDemo();

Future<PickedLocalFile?> pickLocalAudioFile() => impl.pickLocalAudioFile();

Future<PickedLocalFile?> pickLocalLyricsFile() => impl.pickLocalLyricsFile();

void revokeObjectUrl(String url) => impl.revokeObjectUrl(url);
