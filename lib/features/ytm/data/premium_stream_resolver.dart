import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../auth/data/sapisid_hash.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/ytm_models.dart';
import 'signature_decipherer.dart';
import 'ytm_innertube_parser.dart';

/// 認証済み WEB_REMIX 経路で Premium 高音質ストリームを解決する。
///
/// signatureCipher 形式のフォーマットを EJS ソルバーで解読する。
/// 失敗時は null を返し、呼び出し側が匿名経路へフォールバックする。
/// Cookie 値・署名済み URL はログに出さない（itag / ビットレート /
/// 所要時間のみ）。
class PremiumStreamResolver {
  PremiumStreamResolver({
    required this._dio,
    required this._credentialsProvider,
    required this._isIos,
    SignatureDecipherer? decipherer,
  }) {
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

  final Dio _dio;
  final YtmAuthCredentials? Function()? _credentialsProvider;
  final bool _isIos;
  late final SignatureDecipherer _decipherer;

  ({String lib, String core})? _solverScripts;
  ({String playerId, String playerJs, int sts, DateTime fetchedAt})?
  _playerMeta;

  /// Premium フォーマットが返らなかったセッションでは再試行しない。
  bool _disabledForSession = false;

  Future<YtmStreamInfo?> resolve(
    String videoId, {
    String? visitorData,
    CancelToken? cancelToken,
  }) async {
    if (_disabledForSession) return null;
    final creds = _credentialsProvider?.call();
    if (creds == null || !creds.isValid || creds.isServerManaged) {
      return null;
    }
    final stopwatch = Stopwatch()..start();
    try {
      final meta = await _ensurePlayerMeta(cancelToken: cancelToken);
      if (meta == null) {
        _log('player meta unavailable');
        return null;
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
      if (data == null) return null;

      final playability = data['playabilityStatus'];
      final status = playability is Map ? playability['status'] : null;
      if (status != 'OK') {
        _log('playability=$status');
        if (status == 'LOGIN_REQUIRED') {
          _disabledForSession = true;
        }
        return null;
      }

      final streamingData = data['streamingData'];
      final formats = streamingData is Map
          ? streamingData['adaptiveFormats']
          : null;
      if (formats is! List) return null;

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
        // Premium フォーマットなし（非 Premium 等）。このセッションでは
        // 解読コストを払い続けない。
        _log('no premium format; disabling for session');
        _disabledForSession = true;
        return null;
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
          return null;
        }
        final nChallenge = Uri.parse(baseUrl).queryParameters['n'];
        if (nChallenge == null || nChallenge.isEmpty) {
          _log('n challenge missing itag=$itag');
          return null;
        }
        final deciphered = await _decipherer.decipher(
          playerId: meta.playerId,
          playerJs: meta.playerJs,
          sigChallenge: sigChallenge,
          nChallenge: nChallenge,
        );
        if (deciphered == null) {
          _log('decipher failed itag=$itag');
          return null;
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
      return YtmStreamInfo(
        videoId: videoId,
        url: url,
        mimeType: chosen['mimeType'] as String? ?? 'audio/mp4',
        bitrate: bitrate,
        durationSeconds: durationSeconds,
        durationMs: approxMs,
        expiresAt: YtmInnerTubeParser.parseStreamExpiry(url),
        headers: const {'User-Agent': webRemixUserAgent},
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      _log('request failed status=${e.response?.statusCode} type=${e.type}');
      return null;
    } catch (e) {
      _log('failed error=${e.runtimeType}');
      return null;
    }
  }

  /// プラットフォーム別に Premium フォーマットを選ぶ。
  ///
  /// iOS は Opus/WebM を再生できないため AAC（141）のみ。
  /// 774/141 がなければ null（Premium 判定はフォーマット実在で行う）。
  Map<String, dynamic>? _chooseFormat(List<Map<String, dynamic>> formats) {
    final priority = _isIos ? const [141] : const [774, 141];
    for (final itag in priority) {
      for (final fmt in formats) {
        if ((fmt['itag'] as num?)?.toInt() == itag) return fmt;
      }
    }
    return null;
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

  Future<({String lib, String core})> _loadSolverScripts() async {
    final cached = _solverScripts;
    if (cached != null) return cached;
    final lib = await _downloadVerified(ejsLibUrl, ejsLibSha256);
    final core = await _downloadVerified(ejsCoreUrl, ejsCoreSha256);
    final scripts = (lib: lib, core: core);
    _solverScripts = scripts;
    return scripts;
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
        DateTime.now().difference(cached.fetchedAt) <
            const Duration(hours: 6)) {
      return cached;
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
    _log('player meta playerId=$playerId sts=$sts jsLen=${playerJs.length}');
    return meta;
  }

  void _log(String message) {
    // スパイク実測用。本実装ではデバッグビルド限定にする。
    // ignore: avoid_print
    print('[premium-audio] $message');
  }
}
