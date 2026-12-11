import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import 'signature_decipherer.dart';

/// WebView（Android: Chromium / iOS: JavaScriptCore）で EJS ソルバーを
/// 実行する解読器。
///
/// 空白ページのみを読み込み、ナビゲーションは全面禁止、JS チャンネル
/// （ホストバインディング）は登録しない。プレイヤースクリプト由来の
/// コードはこの隔離されたページ内でのみ評価される。
class _WebViewSignatureDecipherer implements SignatureDecipherer {
  _WebViewSignatureDecipherer(this._loadSolverScripts);

  final Future<({String lib, String core})> Function() _loadSolverScripts;

  WebViewController? _controller;
  Future<void>? _initFuture;
  String? _loadedPlayerId;

  /// 解読リクエストを直列化するキュー。
  Future<void> _queue = Future<void>.value();

  @override
  Future<DecipherResult?> decipher({
    required String playerId,
    required String playerJs,
    required String sigChallenge,
    required String nChallenge,
  }) {
    final completer = Completer<DecipherResult?>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(
          await _decipherNow(
            playerId: playerId,
            playerJs: playerJs,
            sigChallenge: sigChallenge,
            nChallenge: nChallenge,
          ),
        );
      } catch (_) {
        completer.complete(null);
      }
    });
    return completer.future;
  }

  Future<DecipherResult?> _decipherNow({
    required String playerId,
    required String playerJs,
    required String sigChallenge,
    required String nChallenge,
  }) async {
    final controller = await _ensureController();
    int? preprocessMs;
    int? evalMs;
    if (_loadedPlayerId != playerId) {
      final loaded = await _runJson(
        controller,
        'globalThis.__kotone.loadPlayer(${jsonEncode(playerId)}, ${jsonEncode(playerJs)})',
      ).timeout(const Duration(seconds: 30));
      if (loaded == null || loaded['error'] != null) {
        _loadedPlayerId = null;
        return null;
      }
      preprocessMs = (loaded['preprocessMs'] as num?)?.toInt();
      evalMs = (loaded['evalMs'] as num?)?.toInt();
      _loadedPlayerId = playerId;
    }

    final solved = await _runJson(
      controller,
      'globalThis.__kotone.solve(${jsonEncode(sigChallenge)}, ${jsonEncode(nChallenge)})',
    ).timeout(const Duration(seconds: 15));
    if (solved == null || solved['error'] != null) {
      return null;
    }
    final sig = solved['sig'];
    final n = solved['n'];
    if (sig is! String || sig.isEmpty || n is! String || n.isEmpty) {
      return null;
    }
    return DecipherResult(
      sig: sig,
      n: n,
      solveMs: (solved['ms'] as num?)?.toInt() ?? 0,
      preprocessMs: preprocessMs,
      evalMs: evalMs,
    );
  }

  Future<WebViewController> _ensureController() async {
    final existing = _controller;
    if (existing != null) {
      await _initFuture;
      return existing;
    }
    final pageLoaded = Completer<void>();
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (_) => NavigationDecision.prevent,
          onPageFinished: (_) {
            if (!pageLoaded.isCompleted) pageLoaded.complete();
          },
        ),
      );
    _controller = controller;
    _initFuture = () async {
      await controller.loadHtmlString(
        '<!doctype html><html><head><meta charset="utf-8"></head><body></body></html>',
      );
      await pageLoaded.future.timeout(const Duration(seconds: 15));
      final scripts = await _loadSolverScripts();
      await controller.runJavaScript(scripts.lib);
      await controller.runJavaScript(
        'Object.assign(globalThis, lib);'
        'globalThis.require = function (name) { return lib[name]; };',
      );
      await controller.runJavaScript(scripts.core);
      await controller.runJavaScript(_bootstrapJs);
    }();
    await _initFuture;
    return controller;
  }

  Future<Map<String, dynamic>?> _runJson(
    WebViewController controller,
    String js,
  ) async {
    final raw = await controller.runJavaScriptReturningResult(js);
    Object? value = raw;
    // Android では文字列結果が JSON エンコードされて返ることがある。
    for (var i = 0; i < 2 && value is String; i++) {
      try {
        value = jsonDecode(value);
      } catch (_) {
        return null;
      }
    }
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  static const String _bootstrapJs = r'''
globalThis.__kotone = {
  fns: null,
  loadPlayer: function (playerId, playerJs) {
    try {
      var t0 = performance.now();
      var out = jsc.default({
        type: 'player',
        player: playerJs,
        output_preprocessed: true,
        requests: []
      });
      var t1 = performance.now();
      if (!out || !out.preprocessed_player) {
        return JSON.stringify({error: 'no_preprocessed'});
      }
      var _result = {};
      var _yt_player = {};
      new Function('_result', '_yt_player', out.preprocessed_player)(
        _result, _yt_player);
      if (typeof _result.n !== 'function' ||
          typeof _result.sig !== 'function') {
        return JSON.stringify({error: 'no_functions'});
      }
      this.fns = _result;
      return JSON.stringify({
        preprocessMs: Math.round(t1 - t0),
        evalMs: Math.round(performance.now() - t1)
      });
    } catch (e) {
      return JSON.stringify({error: (e && e.name) || 'error'});
    }
  },
  solve: function (sig, n) {
    try {
      var t0 = performance.now();
      var solvedSig = this.fns.sig(sig);
      var solvedN = this.fns.n(n);
      return JSON.stringify({
        sig: solvedSig,
        n: solvedN,
        ms: Math.round(performance.now() - t0)
      });
    } catch (e) {
      return JSON.stringify({error: (e && e.name) || 'error'});
    }
  }
};
''';
}

SignatureDecipherer createSignatureDecipherer({
  required Future<({String lib, String core})> Function() loadSolverScripts,
}) {
  return _WebViewSignatureDecipherer(loadSolverScripts);
}
