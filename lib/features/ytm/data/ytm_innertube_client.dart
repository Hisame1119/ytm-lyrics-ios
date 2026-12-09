import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../auth/data/sapisid_hash.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/ytm_models.dart';
import 'ytm_innertube_parser.dart';

/// YouTube Music InnerTube API クライアントの抽象インターフェース。
abstract interface class YtmApiClient {
  Future<List<YtmShelf>> fetchHome({CancelToken? cancelToken});

  Future<List<YtmShelf>> fetchExplore({CancelToken? cancelToken});

  Future<List<YtmTrack>> search(
    String query, {
    YtmSearchFilter filter = YtmSearchFilter.songs,
    CancelToken? cancelToken,
  });

  Future<YtmWatchNextResult> fetchWatchNext(
    String videoId, {
    String? playlistId,
    CancelToken? cancelToken,
  });

  Future<List<YtmShelf>> fetchRelated(
    String browseId, {
    CancelToken? cancelToken,
  });

  Future<List<YtmTrack>> fetchBrowseTracks(
    String browseId, {
    String? params,
    CancelToken? cancelToken,
  });

  Future<YtmOfficialLyricsData?> fetchOfficialLyrics(
    String videoId, {
    CancelToken? cancelToken,
  });

  Future<YtmStreamInfo?> resolveAudioStream(
    String videoId, {
    CancelToken? cancelToken,
  });

  Future<YtmAccountInfo?> fetchAccountInfo({
    YtmAuthCredentials? overrideCredentials,
    CancelToken? cancelToken,
  });

  Future<List<YtmShelf>> fetchLibrary({CancelToken? cancelToken});

  Future<List<YtmTrack>> fetchLikedSongs({CancelToken? cancelToken});

  Future<void> setTrackLikeStatus(
    String videoId, {
    required bool liked,
    CancelToken? cancelToken,
  });
}

/// 匿名ゲストおよび Google アカウント連携で動作する YouTube Music InnerTube API クライアント。
class YtmInnerTubeClient implements YtmApiClient {
  YtmInnerTubeClient({
    Dio? dio,
    bool? isWeb,
    bool? preferNativeHls,
    this._credentialsProvider,
  }) : _dio = dio ?? Dio(),
       _isWeb = isWeb ?? kIsWeb,
       _preferNativeHls =
           preferNativeHls ??
           (!(isWeb ?? kIsWeb) && defaultTargetPlatform == TargetPlatform.iOS);

  static const String webRemixClientVersion = '1.20250101.01.00';
  static const String webRemixUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  static const String iosClientVersion = '20.10.4';
  static const String iosUserAgent =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

  static const String visionOsClientVersion = '0.1';
  static const String visionOsUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';

  final Dio _dio;
  final bool _isWeb;
  final bool _preferNativeHls;
  final YtmAuthCredentials? Function()? _credentialsProvider;
  String? _visitorData;
  String? _visitorAuthKey;

  /// 音声ストリーム URL を Web 実行時のみ同一オリジン Range プロキシへ変換する。
  static String resolvePlaybackUrl(String rawUrl, {bool isWeb = kIsWeb}) {
    final trimmed = rawUrl.trim();
    if (!isWeb || trimmed.isEmpty) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https') {
      return trimmed;
    }
    final host = uri.host.toLowerCase();
    if (host == 'googlevideo.com' || host.endsWith('.googlevideo.com')) {
      return '/api/stream-proxy?url=${Uri.encodeQueryComponent(trimmed)}';
    }
    return trimmed;
  }

  /// HLS マスタープレイリスト URL を Web 実行時のみ音声専用 HLS プロキシへ変換する。
  static String resolveHlsPlaybackUrl(String rawUrl, {bool isWeb = kIsWeb}) {
    final trimmed = rawUrl.trim();
    if (!isWeb || trimmed.isEmpty) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https') {
      return trimmed;
    }
    final host = uri.host.toLowerCase();
    if (host == 'googlevideo.com' || host.endsWith('.googlevideo.com')) {
      return '/api/hls-proxy/audio.m3u8?url=${Uri.encodeQueryComponent(trimmed)}';
    }
    return trimmed;
  }

  /// アートワーク URL を Web CanvasKit / Skwasm 向けにプロキシ経由へ変換する。
  static String? resolveArtworkUrl(String? rawUrl, {bool isWeb = kIsWeb}) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    if (!isWeb) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https') {
      return trimmed;
    }
    final host = uri.host.toLowerCase();
    if (host == 'ytimg.com' ||
        host.endsWith('.ytimg.com') ||
        host == 'googleusercontent.com' ||
        host.endsWith('.googleusercontent.com') ||
        host == 'gstatic.com' ||
        host.endsWith('.gstatic.com') ||
        host == 'ggpht.com' ||
        host.endsWith('.ggpht.com')) {
      return '/api/stream-proxy?url=${Uri.encodeQueryComponent(trimmed)}';
    }
    return trimmed;
  }

  @override
  Future<List<YtmShelf>> fetchHome({CancelToken? cancelToken}) async {
    final json = await _postWebRemix(
      'browse',
      body: {'browseId': 'FEmusic_home'},
      cancelToken: cancelToken,
    );
    final shelves = YtmInnerTubeParser.parseBrowseShelves(json);
    if (shelves.length < 4) {
      final token = YtmInnerTubeParser.extractContinuationToken(json);
      if (token != null) {
        try {
          final contJson = await _postWebRemix(
            'browse',
            body: {'continuation': token},
            cancelToken: cancelToken,
          );
          final extraShelves = YtmInnerTubeParser.parseBrowseShelves(contJson);
          if (extraShelves.isNotEmpty) {
            return [...shelves, ...extraShelves];
          }
        } on DioException catch (e) {
          if (e.type == DioExceptionType.cancel) rethrow;
        } catch (_) {}
      }
    }
    return shelves;
  }

  @override
  Future<List<YtmShelf>> fetchExplore({CancelToken? cancelToken}) async {
    final json = await _postWebRemix(
      'browse',
      body: {'browseId': 'FEmusic_explore'},
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseBrowseShelves(json);
  }

  @override
  Future<List<YtmTrack>> search(
    String query, {
    YtmSearchFilter filter = YtmSearchFilter.songs,
    CancelToken? cancelToken,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const [];
    }
    final body = <String, dynamic>{
      'query': trimmed,
      if (filter.params != null) 'params': filter.params,
    };
    final json = await _postWebRemix(
      'search',
      body: body,
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseSearchResults(json);
  }

  @override
  Future<YtmWatchNextResult> fetchWatchNext(
    String videoId, {
    String? playlistId,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      'videoId': videoId,
      'isAudioOnly': true,
      if (playlistId != null && playlistId.isNotEmpty) 'playlistId': playlistId,
    };
    final json = await _postWebRemix(
      'next',
      body: body,
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseWatchNext(json);
  }

  @override
  Future<List<YtmShelf>> fetchRelated(
    String browseId, {
    CancelToken? cancelToken,
  }) async {
    if (browseId.trim().isEmpty) {
      return const [];
    }
    final json = await _postWebRemix(
      'browse',
      body: {'browseId': browseId},
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseBrowseShelves(json);
  }

  @override
  Future<List<YtmTrack>> fetchBrowseTracks(
    String browseId, {
    String? params,
    CancelToken? cancelToken,
  }) async {
    if (browseId.trim().isEmpty) {
      return const [];
    }
    final json = await _postWebRemix(
      'browse',
      body: {
        'browseId': browseId,
        if (params != null && params.isNotEmpty) 'params': params,
      },
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseBrowseTracks(json);
  }

  @override
  Future<YtmOfficialLyricsData?> fetchOfficialLyrics(
    String videoId, {
    CancelToken? cancelToken,
  }) async {
    if (videoId.trim().isEmpty) {
      return null;
    }
    final watchNext = await fetchWatchNext(videoId, cancelToken: cancelToken);
    final lyricsBrowseId = watchNext.lyricsBrowseId;
    if (lyricsBrowseId == null || lyricsBrowseId.isEmpty) {
      return null;
    }
    final json = await _postWebRemix(
      'browse',
      body: {'browseId': lyricsBrowseId},
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseOfficialLyrics(json);
  }

  @override
  Future<YtmStreamInfo?> resolveAudioStream(
    String videoId, {
    CancelToken? cancelToken,
  }) async {
    if (videoId.trim().isEmpty) {
      return null;
    }
    await _ensureVisitorData(cancelToken: cancelToken);

    final visionOs = await _requestPlayerStream(
      videoId: videoId,
      clientName: 'VISIONOS',
      clientVersion: visionOsClientVersion,
      clientId: '101',
      userAgent: visionOsUserAgent,
      extraClientContext: const {
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice14,1',
        'osName': 'visionOS',
        'osVersion': '1.3.21O771',
      },
      swallowNonCancelErrors: true,
      cancelToken: cancelToken,
    );
    if (visionOs != null) {
      if (_preferNativeHls && !visionOs.isHls && visionOs.hlsUrl != null) {
        final hlsAudio = await _resolveNativeHlsAudioStream(
          visionOs,
          cancelToken: cancelToken,
        );
        if (hlsAudio != null) {
          return hlsAudio;
        }
      }
      return visionOs;
    }

    return _requestPlayerStream(
      videoId: videoId,
      clientName: 'IOS',
      clientVersion: iosClientVersion,
      clientId: '5',
      userAgent: iosUserAgent,
      extraClientContext: const {
        'deviceMake': 'Apple',
        'deviceModel': 'iPhone16,2',
        'osName': 'iPhone',
        'osVersion': '18.3.2.22D82',
      },
      swallowNonCancelErrors: false,
      cancelToken: cancelToken,
    );
  }

  Future<YtmStreamInfo?> _resolveNativeHlsAudioStream(
    YtmStreamInfo visionOs, {
    CancelToken? cancelToken,
  }) async {
    final masterUrl = visionOs.hlsUrl?.trim();
    if (masterUrl == null || masterUrl.isEmpty) {
      return null;
    }
    try {
      final response = await _dio.get<String>(
        masterUrl,
        options: Options(
          headers: const {'User-Agent': visionOsUserAgent},
          responseType: ResponseType.plain,
        ),
        cancelToken: cancelToken,
      );
      final body = response.data;
      if (body == null || body.isEmpty) {
        return null;
      }
      final audioUrl = YtmInnerTubeParser.extractBestHlsAudioPlaylistUrl(
        body,
        baseUrl: masterUrl,
      );
      if (audioUrl == null || audioUrl.isEmpty) {
        return null;
      }
      return YtmStreamInfo(
        videoId: visionOs.videoId,
        url: audioUrl,
        mimeType: 'application/vnd.apple.mpegurl',
        bitrate: visionOs.bitrate,
        durationSeconds: visionOs.durationSeconds,
        durationMs: visionOs.durationMs,
        hlsUrl: audioUrl,
        fallbackUrl: visionOs.url,
        expiresAt:
            YtmInnerTubeParser.parseStreamExpiry(audioUrl) ??
            visionOs.expiresAt,
        isHls: true,
        headers: visionOs.headers,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<YtmStreamInfo?> _requestPlayerStream({
    required String videoId,
    required String clientName,
    required String clientVersion,
    required String clientId,
    required String userAgent,
    required Map<String, dynamic> extraClientContext,
    required bool swallowNonCancelErrors,
    CancelToken? cancelToken,
  }) async {
    final url = _buildEndpointUrl(hostAlias: 'www', endpoint: 'player');
    final payload = <String, dynamic>{
      'context': {
        'client': {
          'clientName': clientName,
          'clientVersion': clientVersion,
          ...extraClientContext,
          'hl': 'ja',
          'gl': 'JP',
          'visitorData': ?_visitorData,
        },
      },
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
    };

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'X-YouTube-Client-Name': clientId,
      'X-YouTube-Client-Version': clientVersion,
      'X-Goog-Visitor-Id': ?_visitorData,
      if (_isWeb)
        'X-Ytm-Target-Ua': userAgent
      else ...{
        'User-Agent': userAgent,
        'Origin': 'https://www.youtube.com',
        'Referer': 'https://www.youtube.com/',
      },
    };

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        url,
        data: payload,
        options: Options(headers: headers),
        cancelToken: cancelToken,
      );

      final data = response.data;
      if (data == null) return null;
      _captureVisitorData(data);

      return YtmInnerTubeParser.parsePlayerStream(
        data,
        requestedVideoId: videoId,
        headers: _isWeb ? const {} : {'User-Agent': userAgent},
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || !swallowNonCancelErrors) {
        rethrow;
      }
      return null;
    }
  }

  Future<void> _ensureVisitorData({CancelToken? cancelToken}) async {
    if (_visitorData != null && _visitorData!.isNotEmpty) {
      return;
    }
    try {
      await _postWebRemix(
        'browse',
        body: {'browseId': 'FEmusic_explore'},
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
    }
  }

  @override
  Future<YtmAccountInfo?> fetchAccountInfo({
    YtmAuthCredentials? overrideCredentials,
    CancelToken? cancelToken,
  }) async {
    final json = await _postWebRemix(
      'account/account_menu',
      body: const {'deviceTheme': 'DEVICE_THEME_SUPPORTED'},
      overrideCredentials: overrideCredentials,
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseAccountInfo(json);
  }

  @override
  Future<List<YtmShelf>> fetchLibrary({CancelToken? cancelToken}) async {
    final json = await _postWebRemix(
      'browse',
      body: const {'browseId': 'FEmusic_library_landing'},
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseBrowseShelves(json);
  }

  @override
  Future<List<YtmTrack>> fetchLikedSongs({CancelToken? cancelToken}) async {
    final json = await _postWebRemix(
      'browse',
      body: const {'browseId': 'FEmusic_liked_videos'},
      cancelToken: cancelToken,
    );
    return YtmInnerTubeParser.parseBrowseTracks(json);
  }

  @override
  Future<void> setTrackLikeStatus(
    String videoId, {
    required bool liked,
    CancelToken? cancelToken,
  }) async {
    if (videoId.trim().isEmpty) return;
    await _postWebRemix(
      liked ? 'like/like' : 'like/removelike',
      body: {
        'target': {'videoId': videoId},
      },
      cancelToken: cancelToken,
    );
  }

  Future<Map<String, dynamic>> _postWebRemix(
    String endpoint, {
    required Map<String, dynamic> body,
    YtmAuthCredentials? overrideCredentials,
    CancelToken? cancelToken,
  }) async {
    final creds = overrideCredentials ?? _credentialsProvider?.call();
    final authKey = (creds != null && creds.isValid)
        ? (creds.isServerManaged ? 'server' : creds.sapisid)
        : 'guest';
    if (overrideCredentials == null && _visitorAuthKey != authKey) {
      _visitorAuthKey = authKey;
      _visitorData = null;
    }

    final url = _buildEndpointUrl(hostAlias: 'music', endpoint: endpoint);
    final payload = <String, dynamic>{
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': webRemixClientVersion,
          'hl': 'ja',
          'gl': 'JP',
          'visitorData': ?_visitorData,
        },
      },
      ...body,
    };

    final authHeaders = (creds != null && creds.isValid)
        ? SapisidHashGenerator.buildAuthHeaders(
            credentials: creds,
            isWeb: _isWeb,
          )
        : const <String, String>{};

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'X-YouTube-Client-Name': '67',
      'X-YouTube-Client-Version': webRemixClientVersion,
      'X-Goog-Visitor-Id': ?_visitorData,
      ...authHeaders,
      if (_isWeb)
        'X-Ytm-Target-Ua': webRemixUserAgent
      else ...{
        'User-Agent': webRemixUserAgent,
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
      },
    };

    final response = await _dio.post<Map<String, dynamic>>(
      url,
      data: payload,
      options: Options(headers: headers),
      cancelToken: cancelToken,
    );

    final data = response.data ?? const <String, dynamic>{};
    _captureVisitorData(data);
    return data;
  }

  String _buildEndpointUrl({
    required String hostAlias,
    required String endpoint,
  }) {
    if (_isWeb) {
      return '/api/ytm-proxy/$hostAlias/youtubei/v1/$endpoint?prettyPrint=false';
    }
    final origin = hostAlias == 'music'
        ? 'https://music.youtube.com'
        : 'https://www.youtube.com';
    return '$origin/youtubei/v1/$endpoint?prettyPrint=false';
  }

  void _captureVisitorData(Map<String, dynamic> json) {
    final ctx = json['responseContext'];
    if (ctx is Map) {
      final vd = ctx['visitorData'];
      if (vd is String && vd.isNotEmpty) {
        _visitorData = vd;
      }
    }
  }
}
