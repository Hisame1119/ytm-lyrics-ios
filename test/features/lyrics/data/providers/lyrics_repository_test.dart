import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/cache/lyrics_offset_store.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/lrclib_lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/lyrics_repository.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/unison_lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/ytm_official_lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';

class _StubHttpClientAdapter implements HttpClientAdapter {
  _StubHttpClientAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<Uri> requestedUris = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requestedUris.add(options.uri);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  const sampleQuery = LyricsQuery(
    videoId: 'Ugr4KKK_SqY',
    title: 'Explorer',
    artist: 'Justice, Connan Mockasin',
    album: 'Hyperdrama',
    durationSeconds: 250,
  );

  group('LyricsRepository & Providers', () {
    test('returns Unison richsync TTML with submitter attribution and skips LRCLIB', () async {
      final adapter = _StubHttpClientAdapter((options) async {
        if (options.uri.host == 'unison.betterlyrics.org') {
          return _jsonResponse({
            'success': true,
            'data': {
              'id': 13529,
              'videoId': 'Ugr4KKK_SqY',
              'song': 'Explorer',
              'artist': 'Justice, Connan Mockasin',
              'album': 'Hyperdrama',
              'lyrics':
                  '<tt xmlns="http://www.w3.org/ns/ttml"><body><div>'
                  '<p begin="00:05.000" end="00:08.000">'
                  '<span begin="00:05.000" end="00:06.500">Deep</span> '
                  '<span begin="00:06.500" end="00:08.000">space</span>'
                  '</p></div></body></tt>',
              'format': 'ttml',
              'syncType': 'richsync',
              'confidence': 'high',
              'submitter': {'keyId': 'curator_42', 'displayName': 'SyncMaster'},
            },
          });
        }
        return _jsonResponse({'message': 'unexpected'}, statusCode: 500);
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final repo = LyricsRepository(
        providers: [
          UnisonLyricsProvider(dio: dio),
          LrclibLyricsProvider(dio: dio),
          const YtmOfficialLyricsProvider(),
        ],
      );

      final first = await repo.getLyrics(sampleQuery);
      expect(first.fromCache, isFalse);
      expect(first.attemptedProviders, ['Unison']);
      expect(first.document.source, LyricsProviderType.unison);
      expect(first.document.syncLevel, LyricsSyncLevel.syllable);
      expect(first.document.confidence, 'high');
      expect(first.document.attribution?.submitterDisplayName, 'SyncMaster');
      expect(
        first.document.attribution?.submitterProfileUrl,
        'https://unison.betterlyrics.org/curator/curator_42',
      );
      expect(adapter.requestedUris.length, 1);

      // キャッシュヒット確認
      final second = await repo.getLyrics(sampleQuery);
      expect(second.fromCache, isTrue);
      expect(adapter.requestedUris.length, 1);
    });

    test('falls back from Unison 404 to LRCLIB /api/get synced LRC', () async {
      final adapter = _StubHttpClientAdapter((options) async {
        if (options.uri.host == 'unison.betterlyrics.org') {
          return _jsonResponse({'success': false}, statusCode: 404);
        }
        if (options.uri.host == 'lrclib.net' &&
            options.uri.path == '/api/get') {
          return _jsonResponse({
            'id': 1,
            'trackName': 'Explorer',
            'artistName': 'Justice',
            'instrumental': false,
            'syncedLyrics': '[00:10.00] Fallback line\n[00:15.00] Next line',
            'plainLyrics': 'Fallback line\nNext line',
          });
        }
        return _jsonResponse({}, statusCode: 404);
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final repo = LyricsRepository(
        providers: [
          UnisonLyricsProvider(dio: dio),
          LrclibLyricsProvider(dio: dio),
          const YtmOfficialLyricsProvider(),
        ],
      );

      final outcome = await repo.getLyrics(sampleQuery);
      expect(outcome.attemptedProviders, ['Unison', 'LRCLIB', 'YouTube Music']);
      expect(outcome.document.source, LyricsProviderType.lrclib);
      expect(outcome.document.syncLevel, LyricsSyncLevel.line);
      expect(outcome.document.lines.first.text, 'Fallback line');
    });

    test(
      'uses LRCLIB /api/search with duration filter when /api/get misses',
      () async {
        final adapter = _StubHttpClientAdapter((options) async {
          if (options.uri.host == 'unison.betterlyrics.org') {
            return _jsonResponse({'success': false}, statusCode: 404);
          }
          if (options.uri.path == '/api/get') {
            return _jsonResponse({}, statusCode: 404);
          }
          if (options.uri.path == '/api/search') {
            return _jsonResponse([
              {
                'trackName': 'Explorer',
                'artistName': 'Justice',
                'duration': 180,
                'syncedLyrics': '[00:01.00] Wrong duration edit',
              },
              {
                'trackName': 'Explorer',
                'artistName': 'Justice',
                'duration': 251,
                'syncedLyrics': '[00:02.00] Exact duration match',
              },
            ]);
          }
          return _jsonResponse({}, statusCode: 404);
        });

        final dio = Dio()..httpClientAdapter = adapter;
        final repo = LyricsRepository(
          providers: [
            UnisonLyricsProvider(dio: dio),
            LrclibLyricsProvider(dio: dio),
          ],
        );

        final outcome = await repo.getLyrics(sampleQuery);
        expect(outcome.document.syncLevel, LyricsSyncLevel.line);
        expect(outcome.document.lines.first.text, 'Exact duration match');
      },
    );

    test('handles LRCLIB instrumental flag cleanly', () async {
      final adapter = _StubHttpClientAdapter((options) async {
        if (options.uri.host == 'lrclib.net') {
          return _jsonResponse({
            'id': 99,
            'trackName': 'Genesis',
            'artistName': 'Justice',
            'instrumental': true,
            'syncedLyrics': null,
            'plainLyrics': null,
          });
        }
        return _jsonResponse({'success': false}, statusCode: 404);
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final repo = LyricsRepository(
        providers: [
          UnisonLyricsProvider(dio: dio),
          LrclibLyricsProvider(dio: dio),
        ],
      );

      final outcome = await repo.getLyrics(sampleQuery);
      expect(outcome.document.syncLevel, LyricsSyncLevel.instrumental);
      expect(outcome.document.lines, isEmpty);
    });
  });

  group('LyricsOffsetStore', () {
    test('persists, loads, and resets offset per track key', () async {
      SharedPreferences.setMockInitialValues({});
      final store = LyricsOffsetStore();

      expect(await store.loadOffsetMs('track_A'), 0);
      await store.saveOffsetMs('track_A', -350);
      await store.saveOffsetMs('track_B', 200);

      expect(await store.loadOffsetMs('track_A'), -350);
      expect(await store.loadOffsetMs('track_B'), 200);

      await store.resetOffsetMs('track_A');
      expect(await store.loadOffsetMs('track_A'), 0);
      expect(await store.loadOffsetMs('track_B'), 200);
    });
  });
}
