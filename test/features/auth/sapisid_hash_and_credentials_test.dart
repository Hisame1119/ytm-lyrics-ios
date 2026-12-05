import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/auth/data/sapisid_hash.dart';
import 'package:ytm_lyrics_ios/features/auth/data/web_server_auth_client.dart';
import 'package:ytm_lyrics_ios/features/auth/domain/auth_models.dart';

void main() {
  group('YtmAuthCredentials.parseFromCookieHeader', () {
    test('extracts SAPISID from standard Cookie header', () {
      final creds = YtmAuthCredentials.parseFromCookieHeader(
        'SID=abc; HSID=def; SAPISID=my_sapisid_value; APISID=ghi',
        now: DateTime.utc(2026, 1, 1),
      );

      expect(creds, isNotNull);
      expect(creds!.sapisid, 'my_sapisid_value');
      expect(creds.isValid, isTrue);
      expect(creds.rawCookie, contains('SAPISID=my_sapisid_value'));
    });

    test(
      'supports Cookie prefix, JSON-escaped string, and __Secure-3PAPISID',
      () {
        final creds = YtmAuthCredentials.parseFromCookieHeader(
          '"Cookie: PREF=f4; __Secure-3PAPISID=sec_3p_value\\nSID=xyz"',
          now: DateTime.utc(2026, 1, 1),
        );

        expect(creds, isNotNull);
        expect(creds!.sapisid, 'sec_3p_value');
        expect(creds.rawCookie.startsWith('Cookie:'), isFalse);
        expect(creds.rawCookie, contains('SID=xyz'));
      },
    );

    test('returns null when SAPISID cookie is absent or input is empty', () {
      expect(YtmAuthCredentials.parseFromCookieHeader(''), isNull);
      expect(
        YtmAuthCredentials.parseFromCookieHeader('SID=abc; PREF=f4'),
        isNull,
      );
    });
  });

  group('SapisidHashGenerator', () {
    test('builds deterministic SAPISIDHASH SHA-1 authorization header', () {
      final now = DateTime.fromMillisecondsSinceEpoch(
        1700000000 * 1000,
        isUtc: true,
      );
      final header = SapisidHashGenerator.buildAuthorizationHeader(
        sapisid: 'test_sid_123',
        origin: 'https://music.youtube.com',
        now: now,
      );

      // sha1("1700000000 test_sid_123 https://music.youtube.com")
      expect(header, startsWith('SAPISIDHASH 1700000000_'));
      expect(header.length, 'SAPISIDHASH 1700000000_'.length + 40);
      expect(
        SapisidHashGenerator.buildAuthorizationHeader(
          sapisid: 'test_sid_123',
          origin: 'https://music.youtube.com',
          now: now,
        ),
        header,
      );
    });

    test('emits native Cookie/Authorization vs Web proxy custom headers', () {
      final now = DateTime.fromMillisecondsSinceEpoch(
        1700000000 * 1000,
        isUtc: true,
      );
      final creds = YtmAuthCredentials(
        rawCookie: 'SAPISID=test_sid_123; SID=abc',
        sapisid: 'test_sid_123',
        savedAt: now,
      );

      final nativeHeaders = SapisidHashGenerator.buildAuthHeaders(
        credentials: creds,
        isWeb: false,
        now: now,
      );
      expect(nativeHeaders['Cookie'], creds.rawCookie);
      expect(
        nativeHeaders['Authorization'],
        startsWith('SAPISIDHASH 1700000000_'),
      );
      expect(nativeHeaders['X-Origin'], 'https://music.youtube.com');
      expect(nativeHeaders['X-Goog-AuthUser'], '0');
      expect(nativeHeaders.containsKey('X-Ytm-Auth-Cookie'), isFalse);

      final webHeaders = SapisidHashGenerator.buildAuthHeaders(
        credentials: creds,
        isWeb: true,
        now: now,
      );
      expect(webHeaders['X-Ytm-Auth-Cookie'], creds.rawCookie);
      expect(
        webHeaders['X-Ytm-Auth-Header'],
        startsWith('SAPISIDHASH 1700000000_'),
      );
      expect(webHeaders['Authorization'], isNull);
      expect(webHeaders['Cookie'], isNull);
    });

    test('supports server-managed credentials without emitting client Cookie headers', () {
      final creds = YtmAuthCredentials(
        rawCookie: '',
        sapisid: '',
        savedAt: DateTime.utc(2026, 2, 1),
        accountName: 'Server User',
        isServerManaged: true,
      );
      expect(creds.isValid, isTrue);

      final roundTripped = YtmAuthCredentials.fromJson(creds.toJson());
      expect(roundTripped, creds);
      expect(roundTripped.isServerManaged, isTrue);

      expect(
        SapisidHashGenerator.buildAuthHeaders(credentials: creds, isWeb: true),
        isEmpty,
      );
    });
  });

  group('WebServerAuthClient', () {
    test(
      'returns unavailable without calling Dio when isWeb is false',
      () async {
        final adapter = _RecordingAdapter(
          (_, _) => throw StateError('unexpected network'),
        );
        final dio = Dio()..httpClientAdapter = adapter;
        final client = WebServerAuthClient(dio: dio, isWeb: false);

        final status = await client.fetchSession();
        expect(status.available, isFalse);
        expect(status.signedIn, isFalse);
        expect(adapter.requests, isEmpty);
      },
    );

    test('calls /api/auth/* endpoints cleanly when isWeb is true', () async {
      final adapter = _RecordingAdapter((options, _) {
        if (options.path == '/api/auth/session' && options.method == 'GET') {
          return {
            'available': true,
            'signedIn': true,
            'accountName': 'Web Session User',
            'accountHandle': '@webuser',
            'pcLoginRunning': false,
            'pcLoginStatus': 'completed',
          };
        }
        if (options.path == '/api/auth/pc-login' && options.method == 'POST') {
          return {
            'available': true,
            'signedIn': false,
            'pcLoginRunning': true,
            'pcLoginStatus': 'running',
            'pcLoginMessage': 'opened',
          };
        }
        return {
          'available': true,
          'signedIn': false,
          'pcLoginRunning': false,
          'pcLoginStatus': 'idle',
        };
      });
      final dio = Dio()..httpClientAdapter = adapter;
      final client = WebServerAuthClient(dio: dio, isWeb: true);

      final session = await client.fetchSession();
      expect(session.available, isTrue);
      expect(session.signedIn, isTrue);
      expect(session.accountName, 'Web Session User');

      final started = await client.startPcBrowserLogin();
      expect(started.pcLoginRunning, isTrue);
      expect(started.pcLoginStatus, 'running');

      await client.clearServerSession();
      expect(adapter.requests.map((r) => '${r.method} ${r.path}'), [
        'GET /api/auth/session',
        'POST /api/auth/pc-login',
        'DELETE /api/auth/session',
      ]);
    });
  });
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._responder);

  final dynamic Function(RequestOptions options, int index) _responder;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final payload = _responder(options, requests.length - 1);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
