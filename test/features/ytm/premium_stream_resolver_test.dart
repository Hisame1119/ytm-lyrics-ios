import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/auth/domain/auth_models.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/premium_script_cache.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/premium_stream_resolver.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/signature_decipherer.dart';

class _FakeDecipherer implements SignatureDecipherer {
  _FakeDecipherer({this.failFirst = false, this.implausible = false});

  final bool failFirst;
  final bool implausible;
  String? lastNChallenge;
  int decipherCalls = 0;
  int prepareCalls = 0;
  int resetCalls = 0;

  @override
  Future<String?> prepare({
    required String playerId,
    required String playerJs,
  }) async {
    prepareCalls++;
    return 'preprocessed-$playerId';
  }

  @override
  Future<bool> preparePreprocessed({
    required String playerId,
    required String preprocessed,
  }) async {
    return true;
  }

  @override
  void reset() {
    resetCalls++;
  }

  @override
  Future<DecipherResult?> decipher({
    required String playerId,
    required String playerJs,
    required String sigChallenge,
    required String nChallenge,
  }) async {
    decipherCalls++;
    lastNChallenge = nChallenge;
    if (failFirst && decipherCalls == 1) return null;
    if (implausible) {
      return const DecipherResult(sig: 'bad sig!', n: 'solved-n', solveMs: 1);
    }
    return DecipherResult(
      sig: 'solved-sig',
      n: nChallenge.isEmpty ? '' : 'solved-n',
      solveMs: 1,
    );
  }
}

class _MemoryCache implements PremiumScriptCache {
  final Map<String, String> entries = {};

  @override
  Future<String?> read(String name) async => entries[name];

  @override
  Future<void> write(String name, String contents) async {
    entries[name] = contents;
  }

  @override
  Future<void> delete(String name) async {
    entries.remove(name);
  }

  @override
  Future<List<String>> listNames() async => entries.keys.toList();
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this._playerResponder);

  final Map<String, dynamic> Function() _playerResponder;
  int playerPosts = 0;
  int iframeGets = 0;
  int baseJsGets = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    if (path.contains('iframe_api')) {
      iframeGets++;
      return ResponseBody.fromString(
        'var a="https:\\/\\/www.youtube.com\\/s\\/player\\/abcd1234\\/www-widgetapi.vflset";',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/javascript'],
        },
      );
    }
    if (path.contains('base.js')) {
      baseJsGets++;
      return ResponseBody.fromString(
        'x={signatureTimestamp:12345};',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/javascript'],
        },
      );
    }
    if (path.contains('github.com')) {
      // ソルバー取得はテスト対象外。ハッシュ不一致で失敗させる。
      return ResponseBody.fromString('not-a-solver', 200);
    }
    playerPosts++;
    return ResponseBody.fromString(
      jsonEncode(_playerResponder()),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final _creds = YtmAuthCredentials(
  rawCookie: 'SAPISID=test_sapisid; SID=test_sid',
  sapisid: 'test_sapisid',
  savedAt: DateTime.utc(2026, 12, 11),
);

Map<String, dynamic> _premiumResponse({
  List<int> itags = const [774, 141],
  bool withN = true,
}) {
  return {
    'playabilityStatus': {'status': 'OK'},
    'videoDetails': {'lengthSeconds': '200'},
    'streamingData': {
      'adaptiveFormats': [
        for (final itag in itags)
          {
            'itag': itag,
            'mimeType': itag == 774
                ? 'audio/webm; codecs="opus"'
                : 'audio/mp4; codecs="mp4a.40.2"',
            'bitrate': itag == 774 ? 270000 : 256000,
            'signatureCipher':
                's=synthetic-challenge&sp=sig&url='
                '${Uri.encodeQueryComponent(withN ? 'https://example.com/videoplayback?n=old-n&itag=$itag' : 'https://example.com/videoplayback?itag=$itag')}',
          },
      ],
    },
  };
}

PremiumStreamResolver _resolver(
  _Adapter adapter, {
  _FakeDecipherer? decipherer,
  _MemoryCache? cache,
  bool isIos = false,
}) {
  return PremiumStreamResolver(
    dio: Dio()..httpClientAdapter = adapter,
    credentialsProvider: () => _creds,
    isIos: isIos,
    decipherer: decipherer ?? _FakeDecipherer(),
    scriptCache: cache ?? _MemoryCache(),
  );
}

void main() {
  group('PremiumStreamResolver.buildDecipheredUrl', () {
    test('replaces n and appends sig', () {
      final url = PremiumStreamResolver.buildDecipheredUrl(
        baseUrl: 'https://example.com/videoplayback?n=old%20value&itag=774',
        sp: 'sig',
        sig: 'abc/def=',
        n: 'new value',
      );
      expect(
        url,
        'https://example.com/videoplayback?n=new+value&itag=774'
        '&sig=abc%2Fdef%3D',
      );
    });

    test('handles n as first parameter and custom sp', () {
      final url = PremiumStreamResolver.buildDecipheredUrl(
        baseUrl: 'https://example.com/videoplayback?itag=141&n=old',
        sp: 'signature',
        sig: 'xyz',
        n: 'pqr',
      );
      expect(
        url,
        'https://example.com/videoplayback?itag=141&n=pqr&signature=xyz',
      );
    });
  });

  group('PremiumStreamResolver.chooseFormat', () {
    List<Map<String, dynamic>> formats(List<int> itags) => [
      for (final itag in itags) {'itag': itag},
    ];

    test('android prefers 774 over 141', () {
      final chosen = PremiumStreamResolver.chooseFormat(
        formats([140, 141, 251, 774]),
        isIos: false,
      );
      expect(chosen?['itag'], 774);
    });

    test('ios excludes opus and picks 141', () {
      final chosen = PremiumStreamResolver.chooseFormat(
        formats([774, 251, 141, 140]),
        isIos: true,
      );
      expect(chosen?['itag'], 141);
    });

    test('no premium format returns null on both platforms', () {
      expect(
        PremiumStreamResolver.chooseFormat(formats([251, 140]), isIos: false),
        isNull,
      );
      expect(
        PremiumStreamResolver.chooseFormat(formats([774, 140]), isIos: true),
        isNull,
      );
    });
  });

  group('PremiumStreamResolver.resolve', () {
    test('resolves deciphered 774 stream', () async {
      final adapter = _Adapter(() => _premiumResponse());
      final info = await _resolver(adapter).resolve('vid1');
      expect(info, isNotNull);
      expect(info!.bitrate, 270000);
      expect(info.url, contains('n=solved-n'));
      expect(info.url, contains('sig=solved-sig'));
    });

    test('ios resolves 141 instead of 774', () async {
      final adapter = _Adapter(() => _premiumResponse());
      final info = await _resolver(adapter, isIos: true).resolve('vid1');
      expect(info!.bitrate, 256000);
      expect(info.mimeType, contains('audio/mp4'));
    });

    test('no premium format does not suppress next track', () async {
      final adapter = _Adapter(() => _premiumResponse(itags: [251, 140]));
      final resolver = _resolver(adapter);
      expect(await resolver.resolve('vid1'), isNull);
      expect(await resolver.resolve('vid2'), isNull);
      expect(adapter.playerPosts, 2);
    });

    test('LOGIN_REQUIRED suppresses retry for same credentials', () async {
      final adapter = _Adapter(
        () => {
          'playabilityStatus': {'status': 'LOGIN_REQUIRED'},
        },
      );
      final resolver = _resolver(adapter);
      expect(await resolver.resolve('vid1'), isNull);
      expect(await resolver.resolve('vid2'), isNull);
      expect(adapter.playerPosts, 1);
    });

    test('decipher failure invalidates cache and retries once', () async {
      final adapter = _Adapter(() => _premiumResponse());
      final decipherer = _FakeDecipherer(failFirst: true);
      final info = await _resolver(
        adapter,
        decipherer: decipherer,
      ).resolve('vid1');
      expect(info, isNotNull);
      expect(decipherer.decipherCalls, 2);
      expect(decipherer.resetCalls, greaterThanOrEqualTo(1));
      // プレイヤーは再取得される。
      expect(adapter.baseJsGets, 2);
    });

    test('player meta is reused from persistent cache', () async {
      final cache = _MemoryCache();
      final adapter1 = _Adapter(() => _premiumResponse());
      await _resolver(adapter1, cache: cache).resolve('vid1');
      expect(adapter1.baseJsGets, 1);

      // 新しいリゾルバ（アプリ再起動相当）でもキャッシュから読む。
      final adapter2 = _Adapter(() => _premiumResponse());
      final info = await _resolver(adapter2, cache: cache).resolve('vid2');
      expect(info, isNotNull);
      expect(adapter2.iframeGets, 0);
      expect(adapter2.baseJsGets, 0);
    });

    test('expired player cache is discarded and refetched', () async {
      final cache = _MemoryCache();
      cache.entries['player.js'] = 'x={signatureTimestamp:11111};';
      cache.entries['player-meta.json'] = jsonEncode({
        'playerId': 'oldplayer',
        'sts': 11111,
        'fetchedAtMs': DateTime.now()
            .subtract(PremiumStreamResolver.playerCacheTtl)
            .subtract(const Duration(minutes: 1))
            .millisecondsSinceEpoch,
      });
      final adapter = _Adapter(() => _premiumResponse());
      final info = await _resolver(adapter, cache: cache).resolve('vid1');
      expect(info, isNotNull);
      expect(adapter.baseJsGets, 1);
    });

    test('corrupted player cache is discarded and refetched', () async {
      final cache = _MemoryCache();
      cache.entries['player.js'] = 'broken';
      cache.entries['player-meta.json'] = 'not-json';
      final adapter = _Adapter(() => _premiumResponse());
      final info = await _resolver(adapter, cache: cache).resolve('vid1');
      expect(info, isNotNull);
      expect(adapter.baseJsGets, 1);
    });

    test('format without n challenge still resolves via sig only', () async {
      final adapter = _Adapter(() => _premiumResponse(withN: false));
      final decipherer = _FakeDecipherer();
      final info = await _resolver(
        adapter,
        decipherer: decipherer,
      ).resolve('vid1');
      expect(info, isNotNull);
      expect(decipherer.lastNChallenge, '');
      expect(info!.url, contains('sig=solved-sig'));
      expect(info.url, isNot(contains('n=')));
    });

    test('implausible decipher result retries once then gives up', () async {
      final adapter = _Adapter(() => _premiumResponse());
      final decipherer = _FakeDecipherer(implausible: true);
      final info = await _resolver(
        adapter,
        decipherer: decipherer,
      ).resolve('vid1');
      expect(info, isNull);
      expect(decipherer.decipherCalls, 2);
    });

    test('preprocessed cache hash mismatch is discarded', () async {
      final cache = _MemoryCache();
      final adapter1 = _Adapter(() => _premiumResponse());
      await _resolver(adapter1, cache: cache).resolve('vid1');
      final key = cache.entries.keys.firstWhere(
        (k) => k.startsWith('preprocessed-'),
      );
      // 本体だけ改竄してハッシュ不一致にする。
      cache.entries[key] = '${cache.entries[key]}tampered';

      final adapter2 = _Adapter(() => _premiumResponse());
      final decipherer2 = _FakeDecipherer();
      final info = await _resolver(
        adapter2,
        decipherer: decipherer2,
        cache: cache,
      ).resolve('vid2');
      expect(info, isNotNull);
      // 汚染キャッシュは使われず前処理からやり直す。
      expect(decipherer2.prepareCalls, greaterThanOrEqualTo(1));
    });

    test('player js hash mismatch in meta is refetched', () async {
      final cache = _MemoryCache();
      final adapter1 = _Adapter(() => _premiumResponse());
      await _resolver(adapter1, cache: cache).resolve('vid1');
      cache.entries['player.js'] = 'x={signatureTimestamp:99999};';

      final adapter2 = _Adapter(() => _premiumResponse());
      final info = await _resolver(adapter2, cache: cache).resolve('vid2');
      expect(info, isNotNull);
      expect(adapter2.baseJsGets, 1);
    });

    test('stale preprocessed and solver caches are cleaned up', () async {
      final cache = _MemoryCache();
      cache.entries['preprocessed-oldplayer.js'] = 'old';
      cache.entries['ejs-0.8.0-lib.js'] = 'old';
      final adapter = _Adapter(() => _premiumResponse());
      final info = await _resolver(adapter, cache: cache).resolve('vid1');
      expect(info, isNotNull);
      // 掃除は非同期で走るため少し待つ。
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(cache.entries.containsKey('preprocessed-oldplayer.js'), isFalse);
      expect(cache.entries.containsKey('ejs-0.8.0-lib.js'), isFalse);
    });

    test('warmUp prepares decipherer without resolving', () async {
      final adapter = _Adapter(() => _premiumResponse());
      final decipherer = _FakeDecipherer();
      await _resolver(adapter, decipherer: decipherer).warmUp();
      expect(decipherer.prepareCalls, 1);
      expect(adapter.playerPosts, 0);
    });
  });
}
