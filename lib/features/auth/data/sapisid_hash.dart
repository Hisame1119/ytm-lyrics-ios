import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../domain/auth_models.dart';

/// InnerTube 認証リクエスト向けの `SAPISIDHASH` ヘッダ生成器。
class SapisidHashGenerator {
  const SapisidHashGenerator._();

  /// `SAPISIDHASH <unix_timestamp>_<sha1(timestamp + " " + SAPISID + " " + origin)>` を生成する。
  static String buildAuthorizationHeader({
    required String sapisid,
    String origin = 'https://music.youtube.com',
    DateTime? now,
  }) {
    final timestampSec =
        ((now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000);
    final raw = '$timestampSec $sapisid $origin';
    final digest = sha1.convert(utf8.encode(raw)).toString();
    return 'SAPISIDHASH ${timestampSec}_$digest';
  }

  /// ネイティブ／Web それぞれに適した InnerTube 認証ヘッダ一式を構築する。
  static Map<String, String> buildAuthHeaders({
    required YtmAuthCredentials credentials,
    String origin = 'https://music.youtube.com',
    required bool isWeb,
    DateTime? now,
  }) {
    if (!credentials.isValid || credentials.isServerManaged) {
      return const {};
    }
    final authValue = buildAuthorizationHeader(
      sapisid: credentials.sapisid,
      origin: origin,
      now: now,
    );

    if (isWeb) {
      return {
        'X-Ytm-Auth-Cookie': credentials.rawCookie,
        'X-Ytm-Auth-Header': authValue,
        'X-Origin': origin,
        'X-Goog-AuthUser': '0',
      };
    }

    return {
      'Cookie': credentials.rawCookie,
      'Authorization': authValue,
      'X-Origin': origin,
      'X-Goog-AuthUser': '0',
    };
  }
}
