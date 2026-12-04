import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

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
}

/// 匿名ゲストとして動作する YouTube Music InnerTube API クライアント。
class YtmInnerTubeClient implements YtmApiClient {
  YtmInnerTubeClient({Dio? dio, bool? isWeb})
    : _dio = dio ?? Dio(),
      _isWeb = isWeb ?? kIsWeb;

  static const String webRemixClientVersion = '1.20250101.01.00';
  static const String webRemixUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  static const String iosClientVersion = '20.10.4';
  static const String iosUserAgent =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

  final Dio _dio;
  final bool _isWeb;
  String? _visitorData;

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
        host.endsWith('.googleusercontent.com')) {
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
    return YtmInnerTubeParser.parseBrowseShelves(json);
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

    final url = _buildEndpointUrl(hostAlias: 'www', endpoint: 'player');
    final payload = <String, dynamic>{
      'context': {
        'client': {
          'clientName': 'IOS',
          'clientVersion': iosClientVersion,
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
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
      'X-YouTube-Client-Name': '5',
      'X-YouTube-Client-Version': iosClientVersion,
      'X-Goog-Visitor-Id': ?_visitorData,
      if (_isWeb)
        'X-Ytm-Target-Ua': iosUserAgent
      else ...{
        'User-Agent': iosUserAgent,
        'Origin': 'https://www.youtube.com',
        'Referer': 'https://www.youtube.com/',
      },
    };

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
      headers: _isWeb ? const {} : {'User-Agent': iosUserAgent},
    );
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

  Future<Map<String, dynamic>> _postWebRemix(
    String endpoint, {
    required Map<String, dynamic> body,
    CancelToken? cancelToken,
  }) async {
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

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'X-YouTube-Client-Name': '67',
      'X-YouTube-Client-Version': webRemixClientVersion,
      'X-Goog-Visitor-Id': ?_visitorData,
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
