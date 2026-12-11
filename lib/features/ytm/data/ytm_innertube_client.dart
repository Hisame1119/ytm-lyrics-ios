import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../auth/data/sapisid_hash.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/ytm_models.dart';
import 'premium_stream_resolver.dart';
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

  /// 音声ストリームを解決する。
  ///
  /// [track] が渡され、匿名経路が UNPLAYABLE（Music Premium 限定曲など）の
  /// 場合は、曲名・アーティスト・再生時間が一致する代替動画（MV 等）を
  /// 検索して音源だけ差し替えるフォールバックが働く。
  ///
  /// [allowPremium] が false の場合は Premium 経路を使わず、匿名経路のみで
  /// 解決する（再生失敗時の回復など、Premium 経路の再試行を避けたい場合）。
  Future<YtmStreamInfo?> resolveAudioStream(
    String videoId, {
    CancelToken? cancelToken,
    YtmTrack? track,
    bool allowPremium = true,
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
    bool? isIos,
    bool? preferNativeHls,
    this._credentialsProvider,
    this._highQualityAudioProvider,
    PremiumAudioResolver? premiumResolver,
    Duration? premiumTimeout,
  }) : _premiumTimeout = premiumTimeout ?? premiumResolveTimeout,
       _dio = dio ?? Dio(),
       _isWeb = isWeb ?? kIsWeb,
       _isIos =
           isIos ??
           (!(isWeb ?? kIsWeb) && defaultTargetPlatform == TargetPlatform.iOS),
       _preferNativeHls =
           preferNativeHls ??
           (isIos ??
               (!(isWeb ?? kIsWeb) &&
                   defaultTargetPlatform == TargetPlatform.iOS)) {
    // Premium 経路は音質設定が配線されている場合のみ有効化する。
    // （テスト等で認証情報だけ渡された場合は匿名経路のみになる）
    // iOS では Premium 経路を無効化する: 0.1.42 の iPhone 実機で
    // Premium 経路（WEB_REMIX progressive）が全曲再生不可になったため、
    // 実機検証が済むまで従来の匿名 HLS 経路のみにする。
    // resolver を作らないことで warmUpPremiumAudio も no-op になる。
    if (!_isWeb &&
        !_isIos &&
        _credentialsProvider != null &&
        _highQualityAudioProvider != null) {
      _premiumResolver =
          premiumResolver ??
          PremiumStreamResolver(
            dio: _dio,
            credentialsProvider: _credentialsProvider,
            isIos: _isIos,
          );
    }
  }

  /// Premium 経路全体のタイムアウト予算。超えたら匿名経路へ落とす。
  /// ウォームアップ済みなら通常 1〜3 秒で解決する。
  static const Duration premiumResolveTimeout = Duration(seconds: 10);

  static const String webRemixClientVersion = '1.20250101.01.00';
  static const String webRemixUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  static const String iosClientVersion = '20.10.4';
  static const String iosUserAgent =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

  static const String visionOsClientVersion = '0.1';
  static const String visionOsUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';

  static const String webClientVersion = '2.20250101.01.00';

  final Dio _dio;
  final bool _isWeb;
  final bool _isIos;
  final bool _preferNativeHls;
  final YtmAuthCredentials? Function()? _credentialsProvider;
  final bool Function()? _highQualityAudioProvider;
  PremiumAudioResolver? _premiumResolver;
  final Duration _premiumTimeout;

  /// Premium 経路のソルバー／プレイヤーを先行取得する。
  /// 高音質設定が有効な場合のみ動作し、再生をブロックしない。
  void warmUpPremiumAudio() {
    final resolver = _premiumResolver;
    if (resolver == null) return;
    if (!(_highQualityAudioProvider?.call() ?? false)) return;
    // ignore: discarded_futures
    resolver.warmUp();
  }

  String? _visitorData;
  String? _visitorAuthKey;

  /// 再生リクエスト専用の匿名 visitorData。
  ///
  /// 認証済みセッションの visitorData を認証ヘッダーなしで再生リクエストに
  /// 付けると特定の曲で弾かれるため、閲覧系の [_visitorData] と分離する。
  String? _playerVisitorData;

  /// 代替 videoId のセッション内キャッシュ（元の videoId → 代替 videoId）。
  ///
  /// Premium 限定曲などで匿名経路が UNPLAYABLE の場合に、検索で見つけた
  /// 代替（MV 等）を次回から直行で使う。成功時のみ格納し、永続化しない。
  final Map<String, String> _alternativeVideoIds = {};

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
    YtmTrack? track,
    bool allowPremium = true,
  }) async {
    if (videoId.trim().isEmpty) {
      return null;
    }
    final metadata = _AlternativeMetadata.fromTrack(track);

    // 認証済み WEB_REMIX 経路（Premium 高音質）を第一候補とする。
    // 失敗・タイムアウト時は従来の匿名経路へフォールバックする。
    final premiumResolver = _premiumResolver;
    if (allowPremium &&
        premiumResolver != null &&
        (_highQualityAudioProvider?.call() ?? false)) {
      // タイムアウト時は子 CancelToken を切って裏処理も止める。
      // 外側のキャンセルも子へ伝播させる。
      final premiumToken = CancelToken();
      StreamSubscription<dynamic>? cancelSub;
      if (cancelToken != null) {
        if (cancelToken.isCancelled) {
          premiumToken.cancel('cancelled');
        } else {
          cancelSub = cancelToken.whenCancel.asStream().listen((_) {
            if (!premiumToken.isCancelled) premiumToken.cancel('cancelled');
          });
        }
      }
      try {
        final premium = await premiumResolver
            .resolve(
              videoId,
              visitorData: _visitorData,
              cancelToken: premiumToken,
            )
            .timeout(
              _premiumTimeout,
              onTimeout: () {
                if (!premiumToken.isCancelled) {
                  premiumToken.cancel('premium timeout');
                }
                return null;
              },
            );
        if (premium != null) {
          return premium;
        }
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel &&
            (cancelToken?.isCancelled ?? false)) {
          rethrow;
        }
      } catch (_) {
        // タイムアウト等は匿名経路へ落とす。
      } finally {
        await cancelSub?.cancel();
      }
    }

    // キャッシュ済みの代替があれば直行する。失敗したら破棄して通常経路へ
    // 落とし、再検索で回復できるようにする。キャッシュ経路のエラー
    // （キャンセル以外）は吸収し、最終的な失敗は従来契約に戻す。
    final cachedAlternative = metadata == null
        ? null
        : _alternativeVideoIds[videoId];
    if (cachedAlternative != null) {
      final cached = await _resolveAnonymousStream(
        cachedAlternative,
        cancelToken: cancelToken,
      );
      if (cached.stream != null) {
        return cached.stream;
      }
      _alternativeVideoIds.remove(videoId);
    }

    final result = await _resolveAnonymousStream(
      videoId,
      cancelToken: cancelToken,
    );
    if (result.stream != null) {
      return result.stream;
    }

    // Premium 限定曲など UNPLAYABLE の場合のみ、代替動画を検索する。
    // ネットワークエラーだけの失敗では検索しない。
    if (result.unplayable && metadata != null) {
      final alternative = await _resolveAlternativeStream(
        videoId,
        metadata,
        cancelToken: cancelToken,
      );
      if (alternative != null) {
        _alternativeVideoIds[videoId] = alternative.videoId;
        return alternative;
      }
    }
    if (result.iosError != null) {
      throw result.iosError!;
    }
    return null;
  }

  /// 匿名経路（VISIONOS → IOS）でストリームを解決する。
  ///
  /// UNPLAYABLE の有無と IOS の例外は戻り値で受け渡す（インスタンス
  /// フィールドだと再生とダウンロードの同時解決で競合するため）。
  /// キャンセルは即座に再送出する。
  Future<({YtmStreamInfo? stream, bool unplayable, DioException? iosError})>
  _resolveAnonymousStream(String videoId, {CancelToken? cancelToken}) async {
    await _ensurePlayerVisitorData(cancelToken: cancelToken);

    final visionOs = await _requestPlayerStream(
      videoId: videoId,
      hostAlias: 'www',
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
      visitorData: _playerVisitorData,
      swallowNonCancelErrors: true,
      captureToPlayerVisitorData: true,
      invalidatePlayerVisitorDataOnUnplayable: true,
      cancelToken: cancelToken,
    );
    final visionOsStream = visionOs.stream;
    if (visionOsStream != null) {
      if (_preferNativeHls &&
          !visionOsStream.isHls &&
          visionOsStream.hlsUrl != null) {
        final hlsAudio = await _resolveNativeHlsAudioStream(
          visionOsStream,
          cancelToken: cancelToken,
        );
        if (hlsAudio != null) {
          return (stream: hlsAudio, unplayable: false, iosError: null);
        }
      }
      return (stream: visionOsStream, unplayable: false, iosError: null);
    }

    ({YtmStreamInfo? stream, bool unplayable}) ios = (
      stream: null,
      unplayable: false,
    );
    DioException? iosError;
    try {
      ios = await _requestPlayerStream(
        videoId: videoId,
        hostAlias: 'www',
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
        visitorData: _playerVisitorData,
        swallowNonCancelErrors: false,
        captureToPlayerVisitorData: true,
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      iosError = e;
    }
    return (
      stream: ios.stream,
      unplayable: visionOs.unplayable || ios.unplayable,
      iosError: iosError,
    );
  }

  /// UNPLAYABLE だった曲の代替動画（MV 等）を検索して解決する。
  ///
  /// 曲名・アーティスト・再生時間の三点一致を通った候補だけを試し、
  /// 自信のある候補がなければ null を返す（誤った曲を再生しない）。
  /// 検索・候補解決のエラー（キャンセル以外）は吸収する。候補の解決から
  /// 再帰的に代替フォールバックは発火させない。
  Future<YtmStreamInfo?> _resolveAlternativeStream(
    String videoId,
    _AlternativeMetadata metadata, {
    CancelToken? cancelToken,
  }) async {
    final List<YtmTrack> results;
    try {
      results = await search(
        '${metadata.title} ${metadata.artist}',
        filter: YtmSearchFilter.videos,
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      return null;
    } catch (_) {
      return null;
    }

    final candidates = results
        .where((candidate) => metadata.matches(videoId, candidate))
        .take(metadata.durationSeconds == null ? 1 : 3);
    for (final candidate in candidates) {
      final result = await _resolveAnonymousStream(
        candidate.videoId,
        cancelToken: cancelToken,
      );
      if (result.stream != null) {
        return result.stream;
      }
    }
    return null;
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

  Future<({YtmStreamInfo? stream, bool unplayable})> _requestPlayerStream({
    required String videoId,
    required String hostAlias,
    required String clientName,
    required String clientVersion,
    required String clientId,
    required String userAgent,
    required Map<String, dynamic> extraClientContext,
    required String? visitorData,
    required bool swallowNonCancelErrors,
    bool captureToPlayerVisitorData = false,
    bool invalidatePlayerVisitorDataOnUnplayable = false,
    CancelToken? cancelToken,
  }) async {
    final url = _buildEndpointUrl(hostAlias: hostAlias, endpoint: 'player');
    final origin = hostAlias == 'music'
        ? 'https://music.youtube.com'
        : 'https://www.youtube.com';
    final payload = <String, dynamic>{
      'context': {
        'client': {
          'clientName': clientName,
          'clientVersion': clientVersion,
          ...extraClientContext,
          'hl': 'ja',
          'gl': 'JP',
          'visitorData': ?visitorData,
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
      'X-Goog-Visitor-Id': ?visitorData,
      if (_isWeb)
        'X-Ytm-Target-Ua': userAgent
      else ...{
        'User-Agent': userAgent,
        'Origin': origin,
        'Referer': '$origin/',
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
      if (data == null) return (stream: null, unplayable: false);
      final playability = data['playabilityStatus'];
      final isUnplayable =
          playability is Map && playability['status'] == 'UNPLAYABLE';
      if (isUnplayable && invalidatePlayerVisitorDataOnUnplayable) {
        _playerVisitorData = null;
      } else if (captureToPlayerVisitorData) {
        final vd = _extractVisitorData(data);
        if (vd != null) {
          _playerVisitorData = vd;
        }
      }

      return (
        stream: YtmInnerTubeParser.parsePlayerStream(
          data,
          requestedVideoId: videoId,
          headers: _isWeb ? const {} : {'User-Agent': userAgent},
        ),
        unplayable: isUnplayable,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || !swallowNonCancelErrors) {
        rethrow;
      }
      return (stream: null, unplayable: false);
    }
  }

  /// 再生リクエスト用の匿名 visitorData を確保する。
  ///
  /// www ホスト宛てに認証ヘッダーなしで取得する。music ホスト経由だと
  /// Web 版でプロキシがサーバー認証を注入し、匿名にならないため。
  /// 取得に失敗しても再生解決自体は諦めず、visitorData なしで続行する。
  Future<void> _ensurePlayerVisitorData({CancelToken? cancelToken}) async {
    if (_playerVisitorData != null && _playerVisitorData!.isNotEmpty) {
      return;
    }
    final url = _buildEndpointUrl(hostAlias: 'www', endpoint: 'browse');
    final payload = <String, dynamic>{
      'context': {
        'client': {
          'clientName': 'WEB',
          'clientVersion': webClientVersion,
          'hl': 'ja',
          'gl': 'JP',
        },
      },
      'browseId': 'FEwhat_to_watch',
    };
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'X-YouTube-Client-Name': '1',
      'X-YouTube-Client-Version': webClientVersion,
      if (_isWeb)
        'X-Ytm-Target-Ua': webRemixUserAgent
      else ...{
        'User-Agent': webRemixUserAgent,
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
      if (data != null) {
        _playerVisitorData = _extractVisitorData(data) ?? _playerVisitorData;
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
    } catch (_) {}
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
    final vd = _extractVisitorData(json);
    if (vd != null) {
      _visitorData = vd;
    }
  }

  String? _extractVisitorData(Map<String, dynamic> json) {
    final ctx = json['responseContext'];
    if (ctx is Map) {
      final vd = ctx['visitorData'];
      if (vd is String && vd.isNotEmpty) {
        return vd;
      }
    }
    return null;
  }
}

/// 代替動画フォールバックの候補判定に使う元曲メタデータ。
class _AlternativeMetadata {
  _AlternativeMetadata._(this.title, this.artist, this.durationSeconds);

  final String title;
  final String artist;
  final int? durationSeconds;

  /// 曲名・アーティストが正規化後も空でない場合のみ有効。
  /// 空文字の包含判定が空虚に真になる誤爆を避ける。
  static _AlternativeMetadata? fromTrack(YtmTrack? track) {
    if (track == null) {
      return null;
    }
    final title = track.title.trim();
    final artist = track.artist.trim();
    if (_normalize(title).isEmpty || _normalize(artist).isEmpty) {
      return null;
    }
    return _AlternativeMetadata._(title, artist, track.durationSeconds);
  }

  bool matches(String originalVideoId, YtmTrack candidate) {
    final candidateId = candidate.videoId.trim();
    if (candidateId.isEmpty || candidateId == originalVideoId) {
      return false;
    }
    if (!_containsEitherWay(_normalize(title), _normalize(candidate.title))) {
      return false;
    }
    if (!_containsEitherWay(
          _normalize(_stripTopic(artist)),
          _normalize(_stripTopic(candidate.artist)),
        ) &&
        !_artistTokensInTitle(candidate.title)) {
      return false;
    }
    final duration = durationSeconds;
    if (duration != null) {
      final candidateDuration = candidate.durationSeconds;
      if (candidateDuration == null ||
          (candidateDuration - duration).abs() > 3) {
        return false;
      }
    }
    return !_hasExclusionWord(title, candidate.title);
  }

  /// アーティスト名の全トークンが候補タイトルに含まれるか。
  ///
  /// 「SawanoHiroyuki[nZk] Feat. mizuki - ViEW」のように、アップロード
  /// チャンネル名がアーティストと一致せず、タイトル側にアーティスト表記が
  /// ある候補を拾う。曲名一致・再生時間一致・除外語チェックと併用する。
  bool _artistTokensInTitle(String candidateTitle) {
    final tokens = _stripTopic(artist)
        .toLowerCase()
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((token) => token.length >= 3)
        .toList();
    if (tokens.isEmpty) {
      return false;
    }
    final normalizedTitle = _normalize(candidateTitle);
    return tokens.every(normalizedTitle.contains);
  }

  /// 小文字化し、文字と数字以外を取り除く（MV の装飾や記号差を吸収する）。
  static String _normalize(String value) {
    return value.toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}]', unicode: true),
      '',
    );
  }

  static bool _containsEitherWay(String a, String b) {
    return a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));
  }

  /// Topic チャンネルの「- Topic」接尾辞を比較用に外す。
  static String _stripTopic(String artist) {
    return artist.replaceAll(
      RegExp(r'\s*-\s*topic\s*$', caseSensitive: false),
      '',
    );
  }

  static const List<String> _exclusionWordsEn = [
    'cover',
    'live',
    'remix',
    'instrumental',
    'karaoke',
    'acoustic',
    'nightcore',
  ];
  static const List<String> _exclusionWordsJa = [
    'カバー',
    '歌ってみた',
    'ライブ',
    'リミックス',
    'インスト',
    'カラオケ',
    '弾いてみた',
    '叩いてみた',
    '踊ってみた',
    'アカペラ',
    'オフボーカル',
  ];

  /// 元タイトルにない除外語を候補タイトルが含むか。
  /// 英語は単語境界で判定し、"Alive" のような部分一致で誤爆しない。
  static bool _hasExclusionWord(String originalTitle, String candidateTitle) {
    final original = originalTitle.toLowerCase();
    final candidate = candidateTitle.toLowerCase();
    for (final word in _exclusionWordsEn) {
      final pattern = RegExp('\\b$word\\b');
      if (pattern.hasMatch(candidate) && !pattern.hasMatch(original)) {
        return true;
      }
    }
    for (final word in _exclusionWordsJa) {
      if (candidate.contains(word) && !original.contains(word)) {
        return true;
      }
    }
    return false;
  }
}
