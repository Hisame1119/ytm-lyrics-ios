import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../auth/data/sapisid_hash.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/ytm_models.dart';

import 'package:flutter/foundation.dart';

import 'premium_script_cache.dart';
import 'signature_decipherer.dart';
import 'ytm_innertube_parser.dart';

/// 認証済み WEB_REMIX 経路で Premium 高音質ストリームを解決する。
///
/// signatureCipher 形式のフォーマットを EJS ソルバーで解読する。
/// 失敗時は null を返し、呼び出し側が匿名経路へフォールバックする。
/// Cookie 値・署名済み URL はログに出さない（itag / ビットレート /
/// 所要時間のみ）。
/// Premium 高音質ストリーム解決の抽象インターフェース。
abstract interface class PremiumAudioResolver {
  Future<YtmStreamInfo?> resolve(
    String videoId, {
    String? visitorData,
    CancelToken? cancelToken,
  });

  /// ソルバー／プレイヤーを先行取得・ロードする。再生をブロックしない。
  Future<void> warmUp();
}

class PremiumStreamResolver implements PremiumAudioResolver {
  PremiumStreamResolver({
    required this._dio,
    required this._credentialsProvider,
    required this._isIos,
    SignatureDecipherer? decipherer,
    PremiumScriptCache? scriptCache,
  }) : _scriptCache = scriptCache ?? createPremiumScriptCache() {
    _decipherer =
        decipherer ??
        createSignatureDecipherer(loadSolverScripts: _loadSolverScripts);
  }

  static const String webRemixClientVersion = '1.20250101.01.00';
  static const String webRemixUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  /// EJS ソルバーはバージョン固定＋ハッシュ検証で取得する。
  /// 更新時はバージョンとハッシュを同時に差し替える。
  static const String ejsVersion = '0.9.0';
  static const String ejsLibUrl =
      'https://github.com/yt-dlp/ejs/releases/download/$ejsVersion/yt.solver.lib.min.js';
  static const String ejsCoreUrl =
      'https://github.com/yt-dlp/ejs/releases/download/$ejsVersion/yt.solver.core.min.js';
  static const String ejsLibSha256 =
      'e6fe4b2737342acc9d89fa5f92d396327f70e4eb440502559dd10698db4eeb92';
  static const String ejsCoreSha256 =
      '0d53402acfb7633a0cef0f7721a4c6afcaf535e69b9929b3735cd91d86b4d304';

  /// プレイヤースクリプトの永続キャッシュ有効期限。
  static const Duration playerCacheTtl = Duration(hours: 12);

  final Dio _dio;
  final YtmAuthCredentials? Function()? _credentialsProvider;
  final bool _isIos;
  final PremiumScriptCache _scriptCache;
  late final SignatureDecipherer _decipherer;

  ({String lib, String core})? _solverScripts;
  ({String playerId, String playerJs, int sts, DateTime fetchedAt})?
  _playerMeta;
  Future<void>? _warmUpFuture;
  String? _preparedPlayerId;

  /// 認証エラー（LOGIN_REQUIRED / 401 / 403）で無効化した認証情報の識別子。
  /// 認証情報が変われば再試行する。曲依存で Premium フォーマットが
  /// ない場合は無効化せず、次曲で再試行する。
  String? _authDisabledKey;

  @override
  Future<void> warmUp() {
    final existing = _warmUpFuture;
    if (existing != null) return existing;
    final future = () async {
      try {
        final creds = _credentialsProvider?.call();
        if (creds == null || !creds.isValid || creds.isServerManaged) {
          return;
        }
        if (_authDisabledKey == creds.sapisid) return;
        final stopwatch = Stopwatch()..start();
        // ソルバー読み込みをプレイヤー取得と並行させる。
        final solverFuture = _loadSolverScripts().then((_) {}, onError: (_) {});
        final meta = await _ensurePlayerMeta();
        await solverFuture;
        if (meta == null) return;
        _log('warmUp metaMs=${stopwatch.elapsedMilliseconds}');
        await _ensureDeciphererPrepared(meta);
        _log(
          'warmUp done playerId=${meta.playerId} totalMs=${stopwatch.elapsedMilliseconds}',
        );
      } catch (_) {
        // ウォームアップ失敗は再生時の通常経路で再試行される。
      } finally {
        _warmUpFuture = null;
      }
    }();
    _warmUpFuture = future;
    return future;
  }

  @override
  Future<YtmStreamInfo?> resolve(
    String videoId, {
    String? visitorData,
    CancelToken? cancelToken,
  }) async {
    final first = await _resolveOnce(
      videoId,
      visitorData: visitorData,
      cancelToken: cancelToken,
    );
    if (first.stream != null || !first.decipherFailed) {
      return first.stream;
    }
    // 解読失敗時はプレイヤーキャッシュを捨てて1回だけ再試行する。
    _log('decipher failed; invalidating player cache and retrying once');
    await _invalidatePlayerCache();
    final second = await _resolveOnce(
      videoId,
      visitorData: visitorData,
      cancelToken: cancelToken,
    );
    return second.stream;
  }

  Future<({YtmStreamInfo? stream, bool decipherFailed})> _resolveOnce(
    String videoId, {
    String? visitorData,
    CancelToken? cancelToken,
  }) async {
    final creds = _credentialsProvider?.call();
    if (creds == null || !creds.isValid || creds.isServerManaged) {
      return (stream: null, decipherFailed: false);
    }
    if (_authDisabledKey == creds.sapisid) {
      return (stream: null, decipherFailed: false);
    }
    final stopwatch = Stopwatch()..start();
    try {
      final meta = await _ensurePlayerMeta(cancelToken: cancelToken);
      if (meta == null) {
        _log('player meta unavailable');
        return (stream: null, decipherFailed: false);
      }

      final payload = <String, dynamic>{
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': webRemixClientVersion,
            'hl': 'ja',
            'gl': 'JP',
            'visitorData': ?visitorData,
          },
        },
        'videoId': videoId,
        'playbackContext': {
          'contentPlaybackContext': {'signatureTimestamp': meta.sts},
        },
        'contentCheckOk': true,
        'racyCheckOk': true,
      };
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'X-YouTube-Client-Name': '67',
        'X-YouTube-Client-Version': webRemixClientVersion,
        'X-Goog-Visitor-Id': ?visitorData,
        ...SapisidHashGenerator.buildAuthHeaders(
          credentials: creds,
          isWeb: false,
        ),
        'User-Agent': webRemixUserAgent,
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
      };

      final response = await _dio.post<Map<String, dynamic>>(
        'https://music.youtube.com/youtubei/v1/player?prettyPrint=false',
        data: payload,
        options: Options(headers: headers),
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data == null) return (stream: null, decipherFailed: false);

      final playability = data['playabilityStatus'];
      final status = playability is Map ? playability['status'] : null;
      if (status != 'OK') {
        _log('playability=$status');
        if (status == 'LOGIN_REQUIRED') {
          _authDisabledKey = creds.sapisid;
        }
        return (stream: null, decipherFailed: false);
      }

      final streamingData = data['streamingData'];
      final formats = streamingData is Map
          ? streamingData['adaptiveFormats']
          : null;
      if (formats is! List) return (stream: null, decipherFailed: false);

      final audioFormats = <Map<String, dynamic>>[];
      for (final fmt in formats) {
        if (fmt is! Map) continue;
        final map = fmt.map((k, v) => MapEntry(k.toString(), v));
        final mime = (map['mimeType'] as String? ?? '').toLowerCase();
        if (!mime.startsWith('audio/')) continue;
        if (map['signatureCipher'] is String || map['url'] is String) {
          audioFormats.add(map);
        }
      }
      _log('audio itags=${audioFormats.map((f) => f['itag']).join(',')}');

      final chosen = _chooseFormat(audioFormats);
      if (chosen == null) {
        // Premium フォーマットなし（非 Premium・曲依存等）。
        // 認証エラーではないため無効化せず、次曲で再試行する。
        _log('no premium format');
        return (stream: null, decipherFailed: false);
      }
      final itag = (chosen['itag'] as num?)?.toInt() ?? 0;
      final bitrate =
          (chosen['bitrate'] as num?)?.toInt() ??
          (chosen['averageBitrate'] as num?)?.toInt() ??
          0;

      final String url;
      int? solveMs;
      int? preprocessMs;
      int? evalMs;
      final directUrl = chosen['url'];
      if (directUrl is String && directUrl.isNotEmpty) {
        url = directUrl;
      } else {
        final cipher = chosen['signatureCipher'] as String;
        final parts = Uri.splitQueryString(cipher);
        final sigChallenge = parts['s'];
        final sp = parts['sp'] ?? 'sig';
        final baseUrl = parts['url'];
        if (sigChallenge == null || baseUrl == null) {
          _log('cipher parse failed itag=$itag');
          return (stream: null, decipherFailed: true);
        }
        final nChallenge = Uri.parse(baseUrl).queryParameters['n'];
        if (nChallenge == null || nChallenge.isEmpty) {
          _log('n challenge missing itag=$itag');
          return (stream: null, decipherFailed: true);
        }
        await _ensureDeciphererPrepared(meta);
        final deciphered = await _decipherer.decipher(
          playerId: meta.playerId,
          playerJs: meta.playerJs,
          sigChallenge: sigChallenge,
          nChallenge: nChallenge,
        );
        if (deciphered == null) {
          _log('decipher failed itag=$itag');
          return (stream: null, decipherFailed: true);
        }
        solveMs = deciphered.solveMs;
        preprocessMs = deciphered.preprocessMs;
        evalMs = deciphered.evalMs;
        url = buildDecipheredUrl(
          baseUrl: baseUrl,
          sp: sp,
          sig: deciphered.sig,
          n: deciphered.n,
        );
      }

      final videoDetails = data['videoDetails'];
      final durationSeconds = videoDetails is Map
          ? int.tryParse(videoDetails['lengthSeconds']?.toString() ?? '')
          : null;
      final approxMs = switch (chosen['approxDurationMs']) {
        num n => n.toInt(),
        String s => int.tryParse(s.trim()),
        _ => null,
      };

      _log(
        'resolved itag=$itag bitrate=$bitrate '
        'solveMs=$solveMs preprocessMs=$preprocessMs evalMs=$evalMs '
        'totalMs=${stopwatch.elapsedMilliseconds}',
      );
      return (
        stream: YtmStreamInfo(
          videoId: videoId,
          url: url,
          mimeType: chosen['mimeType'] as String? ?? 'audio/mp4',
          bitrate: bitrate,
          durationSeconds: durationSeconds,
          durationMs: approxMs,
          expiresAt: YtmInnerTubeParser.parseStreamExpiry(url),
          headers: const {'User-Agent': webRemixUserAgent},
        ),
        decipherFailed: false,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      final status = e.response?.statusCode;
      _log('request failed status=$status type=${e.type}');
      if (status == 401 || status == 403) {
        _authDisabledKey = creds.sapisid;
      }
      return (stream: null, decipherFailed: false);
    } catch (e) {
      _log('failed error=${e.runtimeType}');
      return (stream: null, decipherFailed: false);
    }
  }

  Map<String, dynamic>? _chooseFormat(List<Map<String, dynamic>> formats) {
    return chooseFormat(formats, isIos: _isIos);
  }

  /// プラットフォーム別に Premium フォーマットを選ぶ。
  ///
  /// 優先順位は Android: 774 → 141 → 251 → 140、iOS: 141 → 140
  /// （iOS は Opus/WebM を再生できないため除外）。
  /// ただし Premium 判定は 774/141 の実在で行い、どちらもなければ
  /// null を返して匿名経路へ落とす（251/140 の解読結果は使わない）。
  static Map<String, dynamic>? chooseFormat(
    List<Map<String, dynamic>> formats, {
    required bool isIos,
  }) {
    final priority = isIos ? const [141, 140] : const [774, 141, 251, 140];
    Map<String, dynamic>? chosen;
    for (final itag in priority) {
      for (final fmt in formats) {
        if ((fmt['itag'] as num?)?.toInt() == itag) {
          chosen = fmt;
          break;
        }
      }
      if (chosen != null) break;
    }
    final chosenItag = (chosen?['itag'] as num?)?.toInt();
    if (chosenItag != 774 && chosenItag != 141) return null;
    return chosen;
  }

  /// 解読済み sig / n を URL へ組み込む。
  ///
  /// 他のクエリパラメータのエンコーディングを壊さないよう、
  /// 文字列置換で n を差し替え、sig を末尾に追加する。
  static String buildDecipheredUrl({
    required String baseUrl,
    required String sp,
    required String sig,
    required String n,
  }) {
    final replaced = baseUrl.replaceFirstMapped(
      RegExp(r'([?&]n=)[^&]*'),
      (m) => '${m.group(1)}${Uri.encodeQueryComponent(n)}',
    );
    final separator = replaced.contains('?') ? '&' : '?';
    return '$replaced$separator${Uri.encodeQueryComponent(sp)}='
        '${Uri.encodeQueryComponent(sig)}';
  }

  static String get _solverLibCacheName => 'ejs-$ejsVersion-lib.js';
  static String get _solverCoreCacheName => 'ejs-$ejsVersion-core.js';
  static const String _playerJsCacheName = 'player.js';
  static const String _playerMetaCacheName = 'player-meta.json';

  Future<({String lib, String core})> _loadSolverScripts() async {
    final cached = _solverScripts;
    if (cached != null) return cached;
    final results = await Future.wait([
      _loadVerifiedScript(
        cacheName: _solverLibCacheName,
        url: ejsLibUrl,
        expectedSha256: ejsLibSha256,
      ),
      _loadVerifiedScript(
        cacheName: _solverCoreCacheName,
        url: ejsCoreUrl,
        expectedSha256: ejsCoreSha256,
      ),
    ]);
    final scripts = (lib: results[0], core: results[1]);
    _solverScripts = scripts;
    return scripts;
  }

  /// 永続キャッシュから読み、ハッシュが合わなければ破棄して再取得する。
  Future<String> _loadVerifiedScript({
    required String cacheName,
    required String url,
    required String expectedSha256,
  }) async {
    final cached = await _scriptCache.read(cacheName);
    if (cached != null &&
        sha256.convert(utf8.encode(cached)).toString() == expectedSha256) {
      _log('solver from cache $cacheName');
      return cached;
    }
    _log('solver download $cacheName cached=${cached != null}');
    if (cached != null) {
      await _scriptCache.delete(cacheName);
    }
    final downloaded = await _downloadVerified(url, expectedSha256);
    await _scriptCache.write(cacheName, downloaded);
    return downloaded;
  }

  Future<String> _downloadVerified(String url, String expectedSha256) async {
    final response = await _dio.get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) {
      throw StateError('empty solver script');
    }
    final digest = sha256.convert(bytes).toString();
    if (digest != expectedSha256) {
      throw StateError('solver script hash mismatch');
    }
    return utf8.decode(bytes);
  }

  Future<({String playerId, String playerJs, int sts, DateTime fetchedAt})?>
  _ensurePlayerMeta({CancelToken? cancelToken}) async {
    final cached = _playerMeta;
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) < playerCacheTtl) {
      return cached;
    }
    final fromDisk = await _loadPlayerMetaFromCache();
    if (fromDisk != null) {
      _playerMeta = fromDisk;
      return fromDisk;
    }
    final apiResponse = await _dio.get<String>(
      'https://www.youtube.com/iframe_api',
      options: Options(
        headers: const {'User-Agent': webRemixUserAgent},
        responseType: ResponseType.plain,
      ),
      cancelToken: cancelToken,
    );
    final apiBody = apiResponse.data ?? '';
    final idMatch = RegExp(r'\\?/s\\?/player\\?/([A-Za-z0-9_-]+)\\?/')
        .firstMatch(apiBody);
    if (idMatch == null) {
      _log('player id not found apiLen=${apiBody.length}');
      return null;
    }
    final playerId = idMatch.group(1)!;

    final baseResponse = await _dio.get<String>(
      'https://www.youtube.com/s/player/$playerId/player_ias.vflset/en_US/base.js',
      options: Options(
        headers: const {'User-Agent': webRemixUserAgent},
        responseType: ResponseType.plain,
      ),
      cancelToken: cancelToken,
    );
    final playerJs = baseResponse.data ?? '';
    if (playerJs.isEmpty) return null;
    final stsMatch = RegExp(r'signatureTimestamp[:=](\d+)')
        .firstMatch(playerJs);
    if (stsMatch == null) {
      _log('sts not found jsLen=${playerJs.length}');
      return null;
    }
    final sts = int.parse(stsMatch.group(1)!);

    final meta = (
      playerId: playerId,
      playerJs: playerJs,
      sts: sts,
      fetchedAt: DateTime.now(),
    );
    _playerMeta = meta;
    await _scriptCache.write(_playerJsCacheName, playerJs);
    await _scriptCache.write(
      _playerMetaCacheName,
      jsonEncode({
        'playerId': playerId,
        'sts': sts,
        'fetchedAtMs': meta.fetchedAt.millisecondsSinceEpoch,
      }),
    );
    _log('player meta playerId=$playerId sts=$sts jsLen=${playerJs.length}');
    return meta;
  }

  /// 永続キャッシュのプレイヤーを読む。期限切れ・破損時は破棄して null。
  Future<({String playerId, String playerJs, int sts, DateTime fetchedAt})?>
  _loadPlayerMetaFromCache() async {
    try {
      final metaRaw = await _scriptCache.read(_playerMetaCacheName);
      final playerJs = await _scriptCache.read(_playerJsCacheName);
      if (metaRaw == null || playerJs == null) return null;
      final decoded = jsonDecode(metaRaw);
      if (decoded is! Map) throw const FormatException('meta not object');
      final playerId = decoded['playerId'];
      final sts = decoded['sts'];
      final fetchedAtMs = decoded['fetchedAtMs'];
      if (playerId is! String || sts is! int || fetchedAtMs is! int) {
        throw const FormatException('meta fields invalid');
      }
      final fetchedAt = DateTime.fromMillisecondsSinceEpoch(fetchedAtMs);
      if (DateTime.now().difference(fetchedAt) >= playerCacheTtl) {
        await _invalidatePlayerCache();
        return null;
      }
      _log(
        'player meta from cache playerId=$playerId sts=$sts '
        'jsLen=${playerJs.length}',
      );
      return (
        playerId: playerId,
        playerJs: playerJs,
        sts: sts,
        fetchedAt: fetchedAt,
      );
    } catch (_) {
      await _invalidatePlayerCache();
      return null;
    }
  }

  static String _preprocessedCacheName(String playerId) =>
      'preprocessed-$playerId.js';

  /// 解読器へプレイヤーをロードする。前処理済みキャッシュがあれば
  /// プレイヤー本体（約3MB）の転送と前処理を省略する。
  Future<void> _ensureDeciphererPrepared(
    ({String playerId, String playerJs, int sts, DateTime fetchedAt}) meta,
  ) async {
    if (_preparedPlayerId == meta.playerId) return;
    final cached = await _scriptCache.read(
      _preprocessedCacheName(meta.playerId),
    );
    if (cached != null) {
      final ok = await _decipherer.preparePreprocessed(
        playerId: meta.playerId,
        preprocessed: cached,
      );
      if (ok) {
        _preparedPlayerId = meta.playerId;
        _log('decipherer prepared from preprocessed cache');
        return;
      }
      await _scriptCache.delete(_preprocessedCacheName(meta.playerId));
    }
    final preprocessed = await _decipherer.prepare(
      playerId: meta.playerId,
      playerJs: meta.playerJs,
    );
    if (preprocessed != null) {
      _preparedPlayerId = meta.playerId;
      await _scriptCache.write(
        _preprocessedCacheName(meta.playerId),
        preprocessed,
      );
    }
  }

  Future<void> _invalidatePlayerCache() async {
    final playerId = _playerMeta?.playerId ?? _preparedPlayerId;
    _playerMeta = null;
    _preparedPlayerId = null;
    _decipherer.reset();
    await _scriptCache.delete(_playerJsCacheName);
    await _scriptCache.delete(_playerMetaCacheName);
    if (playerId != null) {
      await _scriptCache.delete(_preprocessedCacheName(playerId));
    }
  }

  void _log(String message) {
    if (kDebugMode || const bool.fromEnvironment('PREMIUM_AUDIO_LOG')) {
      // ignore: avoid_print
      print('[premium-audio] $message');
    }
  }
}
