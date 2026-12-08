import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/ytm_innertube_client.dart';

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
}
