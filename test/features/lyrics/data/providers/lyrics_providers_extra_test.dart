import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/kugou_lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/lrchub_lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/lrclib_lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/lyrics_repository.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/netease_lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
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
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

void main() {
  group('LrchubLyricsProvider', () {
    test(
      'parses dynamic_lrc syllable timing, aligned translations, and offset_ms',
      () async {
        final dio = Dio()
          ..httpClientAdapter = _StubHttpAdapter((options) {
            expect(options.path, endsWith('/api/lyrics'));
            expect(options.queryParameters['track'], 'Lemon');
            expect(options.queryParameters['artist'], '米津玄師');
            expect(options.queryParameters['video_id'], 'SX_ViT4Ra7k');
            return _jsonResponse({
              'track': 'Lemon',
              'artist': '米津玄師',
              'duration': 255,
              'offset_ms': 120,
              'dynamic_lrc':
                  '[00:00.00]<00:00.00>夢<00:00.38>な<00:00.60>ら<00:00.77>ば\n'
                  '[00:01.33]<00:01.33>ど<00:01.64>れ<00:01.99>ほ<00:02.16>ど',
              'synced_lyrics': '[00:00.00]夢ならば\n[00:01.33]どれほど',
              'translations': {
                'en': {
                  'language': 'en',
                  'aligned_lines': [
                    {
                      'id': 0,
                      'source': '夢ならば',
                      'translation': 'If it were a dream',
                    },
                    {'id': 1, 'source': 'どれほど', 'translation': 'How much'},
                  ],
                },
              },
            });
          });

        final provider = LrchubLyricsProvider(
          dio: dio,
          baseUrl: 'https://lrchub.coreone.work',
        );
        final doc = await provider.fetchLyrics(
          const LyricsQuery(
            videoId: 'SX_ViT4Ra7k',
            title: 'Lemon',
            artist: '米津玄師',
            durationSeconds: 256,
          ),
        );

        expect(doc, isNotNull);
        expect(doc!.source, LyricsProviderType.lrchub);
        expect(doc.syncLevel, LyricsSyncLevel.syllable);
        expect(doc.defaultOffsetMs, 120);
        expect(doc.lines, hasLength(2));
        expect(doc.lines.first.spans.map((s) => s.text).toList(), [
          '夢',
          'な',
          'ら',
          'ば',
        ]);
        expect(doc.lines.first.translationsByLang['en'], 'If it were a dream');
        expect(doc.attribution?.providerName, 'LRCHub2');
      },
    );

    test(
      'rejects LRCHub2 result when duration differs by more than 30 seconds',
      () async {
        final dio = Dio()
          ..httpClientAdapter = _StubHttpAdapter((_) {
            return _jsonResponse({
              'track': 'Lemon',
              'artist': '米津玄師',
              'duration': 120,
              'synced_lyrics': '[00:00.00]短縮版',
            });
          });

        final provider = LrchubLyricsProvider(
          dio: dio,
          baseUrl: 'https://lrchub.coreone.work',
        );
        final doc = await provider.fetchLyrics(
          const LyricsQuery(
            videoId: 'vid_short',
            title: 'Lemon',
            artist: '米津玄師',
            durationSeconds: 255,
          ),
        );
        expect(doc, isNull);
      },
    );

    test('matches aligned_lines by source text even when blank interlude lines shift indices', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubHttpAdapter((_) {
          return _jsonResponse({
            'track': 'Lemon',
            'artist': '米津玄師',
            'offset_ms': '150',
            'synced_lyrics':
                '[00:00.00]\n'
                '[00:01.00]夢ならば\n'
                '[00:03.00]\n'
                '[00:05.00]どれほど\n',
            'translations': {
              'en': {
                'language': 'en',
                'aligned_lines': [
                  {'id': 0, 'source': '', 'translation': ''},
                  {
                    'id': 1,
                    'source': '夢ならば',
                    'translation': 'If it were a dream',
                  },
                  {'id': 2, 'source': '', 'translation': ''},
                  {'id': 3, 'source': 'どれほど', 'translation': 'How much'},
                ],
              },
            },
          });
        });

      final provider = LrchubLyricsProvider(
        dio: dio,
        baseUrl: 'https://lrchub.coreone.work',
      );
      final doc = await provider.fetchLyrics(
        const LyricsQuery(
          videoId: 'vid_interlude',
          title: 'Lemon',
          artist: '米津玄師',
        ),
      );

      expect(doc, isNotNull);
      expect(doc!.defaultOffsetMs, 150);
      expect(doc.lines, hasLength(2));
      expect(doc.lines[0].text, '夢ならば');
      expect(doc.lines[0].translationsByLang['en'], 'If it were a dream');
      expect(doc.lines[1].text, 'どれほど');
      expect(doc.lines[1].translationsByLang['en'], 'How much');
    });
  });

  group('NeteaseLyricsProvider', () {
    test('checks sibling release for yrc word timing and attaches ytlrc and yromalrc', () async {
      final requestedLyricIds = <int>[];
      final dio = Dio()
        ..httpClientAdapter = _StubHttpAdapter((options) {
          if (options.path.endsWith('/api/cloudsearch/pc')) {
            return _jsonResponse({
              'result': {
                'songs': [
                  {
                    'id': 101,
                    'name': 'Lemon',
                    'dt': 255000,
                    'ar': [
                      {'name': '米津玄師'},
                    ],
                  },
                  {
                    'id': 102,
                    'name': 'Lemon',
                    'dt': 255300,
                    'ar': [
                      {'name': '米津玄師'},
                    ],
                  },
                ],
              },
            });
          }
          if (options.path.endsWith('/api/song/lyric/v1')) {
            final id = (options.queryParameters['id'] as num).toInt();
            requestedLyricIds.add(id);
            if (id == 101) {
              return _jsonResponse({
                'lrc': {
                  'lyric':
                      '{"t":0,"c":[{"tx":"作词: 米津玄師"}]}\n'
                      '[00:01.00]夢ならば',
                },
              });
            }
            return _jsonResponse({
              'yrc': {
                'lyric':
                    '[1000,1200](1000,400,0)夢(1400,400,0)なら(1800,400,0)ば\n',
              },
              'ytlrc': {'lyric': '[00:01.00]如果这是一场梦\n'},
              'yromalrc': {'lyric': '[00:01.00]yume naraba\n'},
            });
          }
          return _jsonResponse({}, statusCode: 404);
        });

      final provider = NeteaseLyricsProvider(
        dio: dio,
        baseUrl: 'https://music.163.com',
      );
      final doc = await provider.fetchLyrics(
        const LyricsQuery(
          videoId: 'vid_ne',
          title: 'Lemon',
          artist: '米津玄師',
          durationSeconds: 255,
        ),
      );

      expect(requestedLyricIds, [101, 102]);
      expect(doc, isNotNull);
      expect(doc!.source, LyricsProviderType.netease);
      expect(doc.syncLevel, LyricsSyncLevel.syllable);
      expect(doc.lines, hasLength(1));
      expect(doc.lines.first.spans.map((s) => s.text).toList(), [
        '夢',
        'なら',
        'ば',
      ]);
      expect(doc.lines.first.translationsByLang['zh-hans'], '如果这是一场梦');
      expect(doc.lines.first.transliteration, 'yume naraba');
    });

    test(
      'falls back to lrc and filters out NetEase JSON credits and notices',
      () async {
        final dio = Dio()
          ..httpClientAdapter = _StubHttpAdapter((options) {
            if (options.path.endsWith('/api/cloudsearch/pc')) {
              return _jsonResponse({
                'result': {
                  'songs': [
                    {
                      'id': 201,
                      'name': '夜に駆ける',
                      'dt': 260000,
                      'ar': [
                        {'name': 'YOASOBI'},
                      ],
                    },
                  ],
                },
              });
            }
            return _jsonResponse({
              'lrc': {
                'lyric':
                    '{"t":0,"c":[{"tx":"作词: Ayase"}]}\n'
                    '[00:00.00]纯音乐，请欣赏\n'
                    '[00:05.00]沈むように溶けてゆくように\n',
              },
            });
          });

        final provider = NeteaseLyricsProvider(
          dio: dio,
          baseUrl: 'https://music.163.com',
        );
        final doc = await provider.fetchLyrics(
          const LyricsQuery(
            videoId: 'vid_ne2',
            title: '夜に駆ける',
            artist: 'YOASOBI',
            durationSeconds: 260,
          ),
        );

        expect(doc, isNotNull);
        expect(doc!.syncLevel, LyricsSyncLevel.line);
        expect(doc.lines.map((l) => l.text).toList(), ['沈むように溶けてゆくように']);
      },
    );
  });

  group('KugouLyricsProvider', () {
    test('selects best candidate, decodes base64 LRC, and strips KuGou metadata tags', () async {
      final rawLrc =
          '[id:\$00000000]\n'
          '[kana:1111]\n'
          '[00:01.00]夢ならばどれほど\n'
          '[00:05.50]よかったでしょう\n';
      final encoded = base64Encode(utf8.encode(rawLrc));

      final dio = Dio()
        ..httpClientAdapter = _StubHttpAdapter((options) {
          if (options.path.endsWith('/search')) {
            return _jsonResponse({
              'candidates': [
                {
                  'id': 'bad',
                  'accesskey': 'K_BAD',
                  'song': 'Different Song',
                  'singer': 'Other',
                  'duration': 255000,
                  'score': 50,
                },
                {
                  'id': '382052084',
                  'accesskey': 'K_GOOD',
                  'song': 'Lemon',
                  'singer': '米津玄師',
                  'duration': 255500,
                  'score': 60,
                },
              ],
            });
          }
          if (options.path.endsWith('/download')) {
            expect(options.queryParameters['id'], '382052084');
            expect(options.queryParameters['accesskey'], 'K_GOOD');
            return _jsonResponse({'content': encoded});
          }
          return _jsonResponse({}, statusCode: 404);
        });

      final provider = KugouLyricsProvider(
        dio: dio,
        baseUrl: 'https://lyrics.kugou.com',
      );
      final doc = await provider.fetchLyrics(
        const LyricsQuery(
          videoId: 'vid_kg',
          title: 'Lemon',
          artist: '米津玄師',
          durationSeconds: 255,
        ),
      );

      expect(doc, isNotNull);
      expect(doc!.source, LyricsProviderType.kugou);
      expect(doc.syncLevel, LyricsSyncLevel.line);
      expect(doc.lines.map((l) => l.text).toList(), ['夢ならばどれほど', 'よかったでしょう']);
      expect(doc.attribution?.providerName, 'KuGou');
    });

    test(
      'rejects unrelated KuGou candidates even when duration is close',
      () async {
        final dio = Dio()
          ..httpClientAdapter = _StubHttpAdapter((options) {
            if (options.path.endsWith('/search')) {
              return _jsonResponse({
                'candidates': [
                  {
                    'id': '999',
                    'accesskey': 'K_UNRELATED',
                    'song': 'Completely Different',
                    'singer': 'Unknown Singer',
                    'duration': 255000,
                    'score': 90,
                  },
                ],
              });
            }
            return _jsonResponse({}, statusCode: 404);
          });

        final provider = KugouLyricsProvider(
          dio: dio,
          baseUrl: 'https://lyrics.kugou.com',
        );
        final doc = await provider.fetchLyrics(
          const LyricsQuery(
            videoId: 'vid_kg_miss',
            title: 'Lemon',
            artist: '米津玄師',
            durationSeconds: 255,
          ),
        );
        expect(doc, isNull);
      },
    );
  });

  group('LyricsRepository multi-provider chain', () {
    test('falls back through LRCHub2 -> NetEase -> KuGou and selects highest sync precision', () async {
      final emptyDio = Dio()
        ..httpClientAdapter = _StubHttpAdapter((_) => _jsonResponse({}));
      final kugouLrc = base64Encode(utf8.encode('[00:02.00]KuGou line\n'));
      final kugouDio = Dio()
        ..httpClientAdapter = _StubHttpAdapter((options) {
          if (options.path.endsWith('/search')) {
            return _jsonResponse({
              'candidates': [
                {
                  'id': '1',
                  'accesskey': 'A',
                  'song': 'Test Song',
                  'singer': 'Test Artist',
                  'duration': 180000,
                  'score': 60,
                },
              ],
            });
          }
          return _jsonResponse({'content': kugouLrc});
        });

      final repo = LyricsRepository(
        providers: [
          LrchubLyricsProvider(dio: emptyDio, baseUrl: 'https://lrchub.test'),
          NeteaseLyricsProvider(dio: emptyDio, baseUrl: 'https://netease.test'),
          KugouLyricsProvider(dio: kugouDio, baseUrl: 'https://kugou.test'),
        ],
      );

      final outcome = await repo.getLyrics(
        const LyricsQuery(
          videoId: 'v_chain',
          title: 'Test Song',
          artist: 'Test Artist',
          durationSeconds: 180,
        ),
      );

      expect(outcome.attemptedProviders, [
        'LRCHub2',
        'NetEase Cloud Music',
        'KuGou',
      ]);
      expect(outcome.document.source, LyricsProviderType.kugou);
      expect(outcome.document.syncLevel, LyricsSyncLevel.line);
    });

    test('keeps LRCLIB line-synced lyrics even when NetEase returns line-synced with Chinese tlyric', () async {
      final lrclibDio = Dio()
        ..httpClientAdapter = _StubHttpAdapter((_) {
          return _jsonResponse({
            'trackName': 'Lemon',
            'artistName': '米津玄師',
            'duration': 255,
            'syncedLyrics': '[00:01.00]夢ならばどれほど\n[00:05.00]よかったでしょう\n',
          });
        });
      final neteaseDio = Dio()
        ..httpClientAdapter = _StubHttpAdapter((options) {
          if (options.path.contains('/api/cloudsearch/pc')) {
            return _jsonResponse({
              'result': {
                'songs': [
                  {
                    'id': 536622304,
                    'name': 'Lemon',
                    'dt': 255000,
                    'ar': [
                      {'name': '米津玄師'},
                    ],
                  },
                ],
              },
            });
          }
          return _jsonResponse({
            'lrc': {'lyric': '[00:01.00]夢ならばどれほど\n[00:05.00]よかったでしょう\n'},
            'tlyric': {'lyric': '[00:01.00]如果这是一场梦\n[00:05.00]该有多好\n'},
          });
        });

      final repo = LyricsRepository(
        providers: [
          LrclibLyricsProvider(dio: lrclibDio),
          NeteaseLyricsProvider(
            dio: neteaseDio,
            baseUrl: 'https://netease.test',
          ),
        ],
      );

      final outcome = await repo.getLyrics(
        const LyricsQuery(
          videoId: 'v_lrclib_guard',
          title: 'Lemon',
          artist: '米津玄師',
          durationSeconds: 255,
        ),
      );

      expect(outcome.document.source, LyricsProviderType.lrclib);
      expect(outcome.document.syncLevel, LyricsSyncLevel.line);
    });
  });
}
