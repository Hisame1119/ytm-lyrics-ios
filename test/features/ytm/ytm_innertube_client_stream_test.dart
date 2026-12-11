import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/auth/domain/auth_models.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/ytm_innertube_client.dart';
import 'package:ytm_lyrics_ios/features/ytm/domain/ytm_models.dart';

class _PlayerTestAdapter implements HttpClientAdapter {
  _PlayerTestAdapter(this._responder);

  final dynamic Function(RequestOptions options, Map<String, dynamic> body)
  _responder;
  final List<({RequestOptions options, Map<String, dynamic> body})> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bodyMap = options.data is Map
        ? Map<String, dynamic>.from(options.data as Map)
        : <String, dynamic>{};
    calls.add((options: options, body: bodyMap));

    final result = _responder(options, bodyMap);
    if (result is DioException) {
      throw result;
    }
    if (result is String) {
      return ResponseBody.fromString(
        result,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/vnd.apple.mpegurl'],
        },
      );
    }

    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _clientOf(Map<String, dynamic> body) {
  return (body['context'] as Map)['client'] as Map<String, dynamic>;
}

final _testCredentials = YtmAuthCredentials(
  rawCookie: 'SAPISID=test_sapisid; SID=test_sid',
  sapisid: 'test_sapisid',
  savedAt: DateTime.utc(2026, 12, 10),
);

Map<String, dynamic> _playableAudioResponse(String tag) {
  return {
    'playabilityStatus': {'status': 'OK'},
    'videoDetails': {'lengthSeconds': '210'},
    'streamingData': {
      'adaptiveFormats': [
        {
          'itag': 140,
          'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
          'bitrate': 129000,
          'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?tag=$tag',
        },
      ],
    },
  };
}

void main() {
  test(
    'resolveAudioStream tries VISIONOS client first with Safari UA',
    () async {
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_test_123'},
          };
        }
        final client =
            (body['context'] as Map)['client'] as Map<String, dynamic>;
        expect(client['clientName'], 'VISIONOS');
        expect(
          client['clientVersion'],
          YtmInnerTubeClient.visionOsClientVersion,
        );
        expect(options.headers['X-YouTube-Client-Name'], '101');
        return _playableAudioResponse('visionos');
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final nativeClient = YtmInnerTubeClient(dio: dio, isWeb: false);
      final info = await nativeClient.resolveAudioStream('vid_123');

      expect(info, isNotNull);
      expect(info!.url, contains('tag=visionos'));
      expect(info.headers['User-Agent'], YtmInnerTubeClient.visionOsUserAgent);
      expect(
        adapter.calls.where((c) => c.options.path.contains('player')),
        hasLength(1),
      );

      // Web mode delegates target UA via X-Ytm-Target-Ua and leaves stream headers empty
      final webAdapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_web'},
          };
        }
        expect(
          options.headers['X-Ytm-Target-Ua'],
          YtmInnerTubeClient.visionOsUserAgent,
        );
        return _playableAudioResponse('visionos_web');
      });
      final webClient = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = webAdapter,
        isWeb: true,
      );
      final webInfo = await webClient.resolveAudioStream('vid_456');
      expect(webInfo, isNotNull);
      expect(webInfo!.headers, isEmpty);
    },
  );

  test(
    'resolveAudioStream falls back to IOS when VISIONOS fails or is unplayable',
    () async {
      final seenClients = <String>[];
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_fb'},
          };
        }
        final clientName =
            ((body['context'] as Map)['client'] as Map)['clientName'] as String;
        seenClients.add(clientName);
        if (clientName == 'VISIONOS') {
          return {
            'playabilityStatus': {'status': 'UNPLAYABLE'},
          };
        }
        expect(clientName, 'IOS');
        expect(options.headers['X-YouTube-Client-Name'], '5');
        return _playableAudioResponse('ios_fallback');
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      final info = await client.resolveAudioStream('vid_fallback');

      expect(seenClients, ['VISIONOS', 'IOS']);
      expect(info, isNotNull);
      expect(info!.url, contains('tag=ios_fallback'));
      expect(info.headers['User-Agent'], YtmInnerTubeClient.iosUserAgent);
    },
  );

  test('resolveAudioStream falls back to IOS after non-cancel VISIONOS DioException', () async {
    final seenClients = <String>[];
    final adapter = _PlayerTestAdapter((options, body) {
      if (options.path.contains('browse')) {
        return {
          'responseContext': {'visitorData': 'vd_err'},
        };
      }
      final clientName =
          ((body['context'] as Map)['client'] as Map)['clientName'] as String;
      seenClients.add(clientName);
      if (clientName == 'VISIONOS') {
        return DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
        );
      }
      return _playableAudioResponse('ios_recovered');
    });

    final client = YtmInnerTubeClient(
      dio: Dio()..httpClientAdapter = adapter,
      isWeb: false,
    );
    final info = await client.resolveAudioStream('vid_err');

    expect(seenClients, ['VISIONOS', 'IOS']);
    expect(info?.url, contains('tag=ios_recovered'));
  });

  test('preferNativeHls resolves GROUP-ID="234" audio playlist and falls back to itag 140 on error', () async {
    final okAdapter = _PlayerTestAdapter((options, body) {
      if (options.path.contains('browse')) {
        return {
          'responseContext': {'visitorData': 'vd_hls'},
        };
      }
      if (options.path.contains('master.m3u8')) {
        return '''
#EXTM3U
#EXT-X-MEDIA:URI="https://manifest.googlevideo.com/audio_233.m3u8",TYPE=AUDIO,GROUP-ID="233",DEFAULT=YES
#EXT-X-MEDIA:URI="https://manifest.googlevideo.com/expire/1900000999/audio_234.m3u8",TYPE=AUDIO,GROUP-ID="234",DEFAULT=NO
''';
      }
      return {
        'playabilityStatus': {'status': 'OK'},
        'videoDetails': {'lengthSeconds': '239'},
        'streamingData': {
          'hlsManifestUrl':
              'https://manifest.googlevideo.com/expire/1900000888/master.m3u8',
          'adaptiveFormats': [
            {
              'itag': 140,
              'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
              'bitrate': 131072,
              'approxDurationMs': '239373',
              'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?itag=140',
            },
          ],
        },
      };
    });

    final hlsClient = YtmInnerTubeClient(
      dio: Dio()..httpClientAdapter = okAdapter,
      isWeb: false,
      preferNativeHls: true,
    );
    final hlsInfo = await hlsClient.resolveAudioStream('vid_hls_native');
    expect(hlsInfo, isNotNull);
    expect(hlsInfo!.isHls, isTrue);
    expect(
      hlsInfo.url,
      'https://manifest.googlevideo.com/expire/1900000999/audio_234.m3u8',
    );
    expect(
      hlsInfo.fallbackUrl,
      'https://rr1---sn-test.googlevideo.com/videoplayback?itag=140',
    );
    expect(hlsInfo.durationMs, 239373);
    expect(hlsInfo.durationSeconds, 239);

    // Master playlist fetch fails -> gracefully falls back to itag 140
    final failAdapter = _PlayerTestAdapter((options, body) {
      if (options.path.contains('browse')) {
        return {
          'responseContext': {'visitorData': 'vd_hls_fb'},
        };
      }
      if (options.path.contains('master.m3u8')) {
        return DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      return {
        'playabilityStatus': {'status': 'OK'},
        'videoDetails': {'lengthSeconds': '239'},
        'streamingData': {
          'hlsManifestUrl':
              'https://manifest.googlevideo.com/expire/1900000888/master.m3u8',
          'adaptiveFormats': [
            {
              'itag': 140,
              'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
              'bitrate': 131072,
              'approxDurationMs': '239373',
              'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?itag=140',
            },
          ],
        },
      };
    });
    final fbClient = YtmInnerTubeClient(
      dio: Dio()..httpClientAdapter = failAdapter,
      isWeb: false,
      preferNativeHls: true,
    );
    final fbInfo = await fbClient.resolveAudioStream('vid_hls_fb');
    expect(fbInfo, isNotNull);
    expect(fbInfo!.isHls, isFalse);
    expect(fbInfo.url, contains('itag=140'));
    expect(fbInfo.durationMs, 239373);

    expect(
      YtmInnerTubeClient.resolveHlsPlaybackUrl(
        'https://manifest.googlevideo.com/master.m3u8?a=1',
        isWeb: true,
      ),
      '/api/hls-proxy/audio.m3u8?url=https%3A%2F%2Fmanifest.googlevideo.com%2Fmaster.m3u8%3Fa%3D1',
    );
  });

  test(
    'player requests use anonymous visitorData, never the authed browse one',
    () async {
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('music.youtube.com') &&
            options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_authed'},
          };
        }
        if (options.path.contains('www.youtube.com') &&
            options.path.contains('browse')) {
          // 匿名取得は www ホスト宛てで認証ヘッダーが付かない
          expect(options.headers.containsKey('Cookie'), isFalse);
          expect(options.headers.containsKey('Authorization'), isFalse);
          expect(_clientOf(body)['clientName'], 'WEB');
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        final client = _clientOf(body);
        expect(client['clientName'], 'VISIONOS');
        expect(client['visitorData'], 'vd_anon');
        expect(options.headers['X-Goog-Visitor-Id'], 'vd_anon');
        expect(options.headers.containsKey('Cookie'), isFalse);
        expect(options.headers.containsKey('Authorization'), isFalse);
        return _playableAudioResponse('anon_vd');
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
        credentialsProvider: () => _testCredentials,
      );
      // 認証済み閲覧で vd_authed を取り込んでから再生解決する
      await client.fetchExplore();
      final info = await client.resolveAudioStream('vid_anon');

      expect(info?.url, contains('tag=anon_vd'));
    },
  );

  test(
    'anonymous visitorData is cached and invalidated by VISIONOS UNPLAYABLE',
    () async {
      var anonFetchCount = 0;
      var visionOsCount = 0;
      final iosVisitorData = <Object?>[];
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          anonFetchCount++;
          return {
            'responseContext': {'visitorData': 'vd_anon_$anonFetchCount'},
          };
        }
        final client = _clientOf(body);
        if (client['clientName'] == 'VISIONOS') {
          visionOsCount++;
          if (visionOsCount == 1) {
            expect(client['visitorData'], 'vd_anon_1');
            return {
              'playabilityStatus': {'status': 'UNPLAYABLE'},
            };
          }
          expect(client['visitorData'], 'vd_anon_2');
          return _playableAudioResponse('visionos_second');
        }
        iosVisitorData.add(client['visitorData']);
        return _playableAudioResponse('ios_no_vd');
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      final first = await client.resolveAudioStream('vid_first');
      expect(first?.url, contains('tag=ios_no_vd'));
      // 破棄された回の IOS は visitorData なし
      expect(iosVisitorData, [null]);
      expect(anonFetchCount, 1);

      final second = await client.resolveAudioStream('vid_second');
      expect(second?.url, contains('tag=visionos_second'));
      // 次回解決で匿名 visitorData を再取得する
      expect(anonFetchCount, 2);
    },
  );

  test(
    'UNPLAYABLE with track metadata falls back to alternative video',
    () async {
      final searchedQueries = <String>[];
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          searchedQueries.add(body['query'] as String);
          expect(body['params'], YtmSearchFilter.videos.params);
          return _searchResponse([
            _searchItem(
              videoId: 'mv_fortune',
              title: 'fortune / はしメロ：Music Video',
              artist: 'はしメロ',
              duration: '2:40',
            ),
          ]);
        }
        final videoId = body['videoId'];
        if (videoId == 'mv_fortune') {
          return _playableAudioResponse('mv');
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      final info = await client.resolveAudioStream(
        'atv_fortune',
        track: const YtmTrack(
          videoId: 'atv_fortune',
          title: 'fortune',
          artist: 'はしメロ - Topic',
          durationSeconds: 160,
        ),
      );

      expect(info?.url, contains('tag=mv'));
      expect(info?.videoId, 'mv_fortune');
      expect(searchedQueries, ['fortune はしメロ - Topic']);
    },
  );

  test(
    'alternative matches artist tokens in candidate title when channel differs',
    () async {
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          return _searchResponse([
            // アーティストのトークンが一部欠けた候補は拾わない
            _searchItem(
              videoId: 'cand_partial',
              title: 'SawanoHiroyuki - ViEW',
              artist: 'some channel',
              duration: '3:30',
            ),
            // チャンネル名は違うがタイトルにアーティスト表記がある候補
            _searchItem(
              videoId: 'cand_view',
              title: 'SawanoHiroyuki[nZk] Feat. mizuki - ViEW「2V-ALK」',
              artist: 'Melodic Star',
              duration: '3:30',
            ),
          ]);
        }
        if (body['videoId'] == 'cand_view') {
          return _playableAudioResponse('view_alt');
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      final info = await client.resolveAudioStream(
        'atv_view',
        track: const YtmTrack(
          videoId: 'atv_view',
          title: 'ViEW',
          artist: 'SawanoHiroyuki[nZk]:mizuki',
          durationSeconds: 210,
        ),
      );

      expect(info?.url, contains('tag=view_alt'));
      expect(info?.videoId, 'cand_view');
    },
  );
  test(
    'alternative candidates must match title, artist, duration and exclusions',
    () async {
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          return _searchResponse([
            // タイトル不一致
            _searchItem(
              videoId: 'cand_title',
              title: 'another song',
              artist: 'はしメロ',
              duration: '2:40',
            ),
            // アーティスト不一致
            _searchItem(
              videoId: 'cand_artist',
              title: 'fortune',
              artist: 'someone else',
              duration: '2:40',
            ),
            // 再生時間不一致
            _searchItem(
              videoId: 'cand_duration',
              title: 'fortune',
              artist: 'はしメロ',
              duration: '3:30',
            ),
            // 除外語（歌ってみた）
            _searchItem(
              videoId: 'cand_cover',
              title: 'fortune 歌ってみた',
              artist: 'はしメロ',
              duration: '2:40',
            ),
            // 除外語（live、単語境界）
            _searchItem(
              videoId: 'cand_live',
              title: 'fortune (Live)',
              artist: 'はしメロ',
              duration: '2:40',
            ),
            // 自分自身
            _searchItem(
              videoId: 'atv_fortune',
              title: 'fortune',
              artist: 'はしメロ',
              duration: '2:40',
            ),
          ]);
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      final info = await client.resolveAudioStream(
        'atv_fortune',
        track: const YtmTrack(
          videoId: 'atv_fortune',
          title: 'fortune',
          artist: 'はしメロ',
          durationSeconds: 160,
        ),
      );

      expect(info, isNull);
      // 候補の player リクエストは元の曲の2回（VISIONOS / IOS）だけ
      expect(
        adapter.calls.where((c) => c.options.path.contains('player')),
        hasLength(2),
      );
    },
  );

  test('no alternative search without UNPLAYABLE or track metadata', () async {
    var searchCount = 0;
    _PlayerTestAdapter makeAdapter(dynamic Function() playerResult) {
      return _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          searchCount++;
          return _searchResponse(const []);
        }
        return playerResult();
      });
    }

    const track = YtmTrack(
      videoId: 'atv_x',
      title: 'fortune',
      artist: 'はしメロ',
      durationSeconds: 160,
    );

    // ネットワークエラーだけの失敗では検索しない（IOS 例外を再送出）
    final errorAdapter = makeAdapter(
      () => DioException(
        requestOptions: RequestOptions(path: '/player'),
        type: DioExceptionType.connectionError,
        message: 'offline',
      ),
    );
    final errorClient = YtmInnerTubeClient(
      dio: Dio()..httpClientAdapter = errorAdapter,
      isWeb: false,
    );
    await expectLater(
      errorClient.resolveAudioStream('atv_x', track: track),
      throwsA(isA<DioException>()),
    );
    expect(searchCount, 0);

    // メタデータなしでは検索しない
    final unplayableAdapter = makeAdapter(
      () => {
        'playabilityStatus': {'status': 'UNPLAYABLE'},
      },
    );
    final unplayableClient = YtmInnerTubeClient(
      dio: Dio()..httpClientAdapter = unplayableAdapter,
      isWeb: false,
    );
    expect(await unplayableClient.resolveAudioStream('atv_x'), isNull);
    expect(searchCount, 0);

    // 曲名・アーティストが空でも検索しない
    expect(
      await unplayableClient.resolveAudioStream(
        'atv_x',
        track: const YtmTrack(videoId: 'atv_x', title: '', artist: 'はしメロ'),
      ),
      isNull,
    );
    expect(
      await unplayableClient.resolveAudioStream(
        'atv_x',
        track: const YtmTrack(videoId: 'atv_x', title: 'fortune', artist: ' '),
      ),
      isNull,
    );
    expect(searchCount, 0);
  });

  test(
    'alternative search tries at most 3 candidates, second can succeed',
    () async {
      final triedVideoIds = <String>[];
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          return _searchResponse([
            for (var i = 1; i <= 5; i++)
              _searchItem(
                videoId: 'cand_$i',
                title: 'fortune',
                artist: 'はしメロ',
                duration: '2:40',
              ),
          ]);
        }
        final videoId = body['videoId'] as String;
        if (videoId.startsWith('cand_')) {
          triedVideoIds.add(videoId);
          if (videoId == 'cand_2') {
            return _playableAudioResponse('cand2');
          }
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      final info = await client.resolveAudioStream(
        'atv_fortune',
        track: const YtmTrack(
          videoId: 'atv_fortune',
          title: 'fortune',
          artist: 'はしメロ',
          durationSeconds: 160,
        ),
      );

      expect(info?.url, contains('tag=cand2'));
      // cand_1 は VISIONOS / IOS の2回、cand_2 は VISIONOS で成功
      expect(triedVideoIds, ['cand_1', 'cand_1', 'cand_2']);
    },
  );

  test(
    'cached alternative is used directly and evicted when it fails',
    () async {
      var searchCount = 0;
      var mvPlayable = true;
      final playerVideoIds = <String>[];
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          searchCount++;
          return _searchResponse([
            _searchItem(
              videoId: 'mv_fortune',
              title: 'fortune / はしメロ：Music Video',
              artist: 'はしメロ',
              duration: '2:40',
            ),
          ]);
        }
        final videoId = body['videoId'] as String;
        playerVideoIds.add(videoId);
        if (videoId == 'mv_fortune' && mvPlayable) {
          return _playableAudioResponse('mv');
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      const track = YtmTrack(
        videoId: 'atv_fortune',
        title: 'fortune',
        artist: 'はしメロ',
        durationSeconds: 160,
      );

      final first = await client.resolveAudioStream(
        'atv_fortune',
        track: track,
      );
      expect(first?.videoId, 'mv_fortune');
      expect(searchCount, 1);

      // 2回目は元の曲を試さず代替へ直行し、検索もしない
      playerVideoIds.clear();
      final second = await client.resolveAudioStream(
        'atv_fortune',
        track: track,
      );
      expect(second?.videoId, 'mv_fortune');
      expect(searchCount, 1);
      expect(playerVideoIds, ['mv_fortune']);

      // 代替が再生できなくなったら破棄して再検索する
      mvPlayable = false;
      final third = await client.resolveAudioStream(
        'atv_fortune',
        track: track,
      );
      expect(third, isNull);
      expect(searchCount, 2);
    },
  );

  test(
    'search and candidate errors are absorbed into the existing contract',
    () async {
      const track = YtmTrack(
        videoId: 'atv_fortune',
        title: 'fortune',
        artist: 'はしメロ',
        durationSeconds: 160,
      );

      // 検索が HTTP エラーでも null（IOS 例外なしの場合）
      final searchErrorAdapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          return DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            message: 'search_http_error',
          );
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });
      final searchErrorClient = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = searchErrorAdapter,
        isWeb: false,
      );
      expect(
        await searchErrorClient.resolveAudioStream('atv_fortune', track: track),
        isNull,
      );

      // VISIONOS UNPLAYABLE + IOS 例外の混合でも発火し、成功すれば返す
      final mixedAdapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          return _searchResponse([
            _searchItem(
              videoId: 'mv_fortune',
              title: 'fortune / はしメロ：Music Video',
              artist: 'はしメロ',
              duration: '2:40',
            ),
          ]);
        }
        final clientName = _clientOf(body)['clientName'];
        if (body['videoId'] == 'mv_fortune') {
          return _playableAudioResponse('mv_mixed');
        }
        if (clientName == 'IOS') {
          return DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            message: 'ios_http_error',
          );
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });
      final mixedClient = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = mixedAdapter,
        isWeb: false,
      );
      final mixedInfo = await mixedClient.resolveAudioStream(
        'atv_fortune',
        track: track,
      );
      expect(mixedInfo?.url, contains('tag=mv_mixed'));

      // 代替も失敗したら元の IOS 例外を再送出する
      final failAdapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          return _searchResponse(const []);
        }
        final clientName = _clientOf(body)['clientName'];
        if (clientName == 'IOS') {
          return DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            message: 'ios_http_error',
          );
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });
      final failClient = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = failAdapter,
        isWeb: false,
      );
      await expectLater(
        failClient.resolveAudioStream('atv_fortune', track: track),
        throwsA(
          isA<DioException>().having(
            (e) => e.message,
            'message',
            'ios_http_error',
          ),
        ),
      );

      // 候補1件目の IOS 例外で2件目を試す
      final candidateErrorAdapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return {
            'responseContext': {'visitorData': 'vd_anon'},
          };
        }
        if (options.path.contains('search')) {
          return _searchResponse([
            _searchItem(
              videoId: 'cand_1',
              title: 'fortune',
              artist: 'はしメロ',
              duration: '2:40',
            ),
            _searchItem(
              videoId: 'cand_2',
              title: 'fortune',
              artist: 'はしメロ',
              duration: '2:40',
            ),
          ]);
        }
        final clientName = _clientOf(body)['clientName'];
        if (body['videoId'] == 'cand_2') {
          return _playableAudioResponse('cand2_after_error');
        }
        if (body['videoId'] == 'cand_1' && clientName == 'IOS') {
          return DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            message: 'cand1_ios_error',
          );
        }
        return {
          'playabilityStatus': {'status': 'UNPLAYABLE'},
        };
      });
      final candidateErrorClient = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = candidateErrorAdapter,
        isWeb: false,
      );
      final candidateInfo = await candidateErrorClient.resolveAudioStream(
        'atv_fortune',
        track: track,
      );
      expect(candidateInfo?.url, contains('tag=cand2_after_error'));
    },
  );

  test('cancel rethrows immediately without further attempts', () async {
    // 匿名取得でのキャンセル
    final cancelAdapter = _PlayerTestAdapter((options, body) {
      return DioException(
        requestOptions: options,
        type: DioExceptionType.cancel,
      );
    });
    final cancelClient = YtmInnerTubeClient(
      dio: Dio()..httpClientAdapter = cancelAdapter,
      isWeb: false,
      credentialsProvider: () => _testCredentials,
    );
    await expectLater(
      cancelClient.resolveAudioStream('vid_cancel'),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    expect(cancelAdapter.calls, hasLength(1));

    // 代替検索段階でのキャンセルも再送出される
    final searchCancelAdapter = _PlayerTestAdapter((options, body) {
      if (options.path.contains('browse')) {
        return {
          'responseContext': {'visitorData': 'vd_anon'},
        };
      }
      if (options.path.contains('search')) {
        return DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
        );
      }
      return {
        'playabilityStatus': {'status': 'UNPLAYABLE'},
      };
    });
    final searchCancelClient = YtmInnerTubeClient(
      dio: Dio()..httpClientAdapter = searchCancelAdapter,
      isWeb: false,
    );
    await expectLater(
      searchCancelClient.resolveAudioStream(
        'atv_fortune',
        track: const YtmTrack(
          videoId: 'atv_fortune',
          title: 'fortune',
          artist: 'はしメロ',
          durationSeconds: 160,
        ),
      ),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
  });

  test(
    'anonymous visitorData fetch failure still tries IOS without visitorData',
    () async {
      final adapter = _PlayerTestAdapter((options, body) {
        if (options.path.contains('browse')) {
          return DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        final client = _clientOf(body);
        if (client['clientName'] == 'VISIONOS') {
          return {
            'playabilityStatus': {'status': 'UNPLAYABLE'},
          };
        }
        expect(client['clientName'], 'IOS');
        expect(client['visitorData'], isNull);
        return _playableAudioResponse('ios_no_anon_vd');
      });

      final client = YtmInnerTubeClient(
        dio: Dio()..httpClientAdapter = adapter,
        isWeb: false,
      );
      final info = await client.resolveAudioStream('vid_no_anon_vd');
      expect(info?.url, contains('tag=ios_no_anon_vd'));
    },
  );
}

Map<String, dynamic> _searchItem({
  required String videoId,
  required String title,
  required String artist,
  required String duration,
}) {
  return {
    'musicResponsiveListItemRenderer': {
      'flexColumns': [
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {
                  'text': title,
                  'navigationEndpoint': {
                    'watchEndpoint': {'videoId': videoId},
                  },
                },
              ],
            },
          },
        },
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {'text': '動画'},
                {'text': ' • '},
                {'text': artist},
                {'text': ' • '},
                {'text': duration},
              ],
            },
          },
        },
      ],
    },
  };
}

Map<String, dynamic> _searchResponse(List<Map<String, dynamic>> items) {
  return {
    'contents': {
      'tabbedSearchResultsRenderer': {
        'tabs': [
          {
            'tabRenderer': {
              'selected': true,
              'content': {
                'sectionListRenderer': {
                  'contents': [
                    {
                      'musicShelfRenderer': {'contents': items},
                    },
                  ],
                },
              },
            },
          },
        ],
      },
    },
  };
}
