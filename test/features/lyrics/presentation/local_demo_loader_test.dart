import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/audio/local_audio_player.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/audio/local_demo_loader.dart';

void main() {
  group('LocalDemoManifest', () {
    test('parses valid manifest with explicit and default fields', () {
      final full = LocalDemoManifest.fromJson({
        'videoId': 'vid_abc',
        'title': 'Sample Title',
        'artist': 'Sample Artist',
        'audioPath': 'local_demo/demo_audio.opus',
        'fallbackAudioPath': 'local_demo/demo_audio.m4a',
        'coverPath': 'local_demo/demo_cover.jpg',
        'lyricsPath': 'local_demo/demo_lyrics.ttml',
        'format': 'ttml',
      });

      expect(full.videoId, 'vid_abc');
      expect(full.title, 'Sample Title');
      expect(full.artist, 'Sample Artist');
      expect(full.audioPath, 'local_demo/demo_audio.opus');
      expect(full.fallbackAudioPath, 'local_demo/demo_audio.m4a');
      expect(full.coverPath, 'local_demo/demo_cover.jpg');
      expect(full.lyricsPath, 'local_demo/demo_lyrics.ttml');
      expect(full.format, 'ttml');

      final minimal = LocalDemoManifest.fromJson({
        'title': 'Minimal Title',
        'artist': 'Minimal Artist',
        'audioPath': 'local_demo/a.opus',
        'lyricsPath': 'local_demo/b.ttml',
      });
      expect(minimal.videoId, 'local_demo');
      expect(minimal.format, 'ttml');
      expect(minimal.fallbackAudioPath, isNull);
      expect(minimal.coverPath, isNull);
    });

    test(
      'throws FormatException when required fields are missing or empty',
      () {
        expect(
          () => LocalDemoManifest.fromJson({
            'artist': 'A',
            'audioPath': 'a.opus',
            'lyricsPath': 'b.ttml',
          }),
          throwsFormatException,
        );
        expect(
          () => LocalDemoManifest.fromJson({
            'title': '   ',
            'artist': 'A',
            'audioPath': 'a.opus',
            'lyricsPath': 'b.ttml',
          }),
          throwsFormatException,
        );
        expect(
          () => LocalDemoManifest.fromJson({
            'title': 'T',
            'artist': 'A',
            'audioPath': 123,
            'lyricsPath': 'b.ttml',
          }),
          throwsFormatException,
        );
      },
    );
  });

  group('Non-web stubs', () {
    test('return safe defaults and no-ops on VM/test platform', () async {
      final player = createLocalAudioPlayer();
      expect(player.isSupported, isFalse);
      expect(player.isLoaded, isFalse);
      expect(player.isPlaying, isFalse);
      await player.loadUrl('local_demo/demo_audio.opus');
      expect(await player.play(), isFalse);
      player.pause();
      player.seekToMs(1000);
      player.setLooping(true);
      player.setVolume(0.5);
      player.dispose();

      expect(await loadBundledLocalDemo(), isNull);
      expect(await pickLocalAudioFile(), isNull);
      expect(await pickLocalLyricsFile(), isNull);
      revokeObjectUrl('blob:http://localhost/123');
    });
  });
}
