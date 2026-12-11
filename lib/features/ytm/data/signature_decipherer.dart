import 'signature_decipherer_stub.dart'
    if (dart.library.io) 'signature_decipherer_io.dart'
    as impl;

/// sig / n チャレンジの解読結果。
class DecipherResult {
  const DecipherResult({
    required this.sig,
    required this.n,
    required this.solveMs,
    this.preprocessMs,
    this.evalMs,
  });

  final String sig;
  final String n;

  /// チャレンジ解読自体の所要時間（ミリ秒）。
  final int solveMs;

  /// プレイヤースクリプトの前処理時間。キャッシュ済みの場合は null。
  final int? preprocessMs;

  /// 前処理済みスクリプトの評価時間。キャッシュ済みの場合は null。
  final int? evalMs;
}

/// EJS ソルバーで signatureCipher の sig / n を解読する抽象インターフェース。
abstract interface class SignatureDecipherer {
  Future<DecipherResult?> decipher({
    required String playerId,
    required String playerJs,
    required String sigChallenge,
    required String nChallenge,
  });
}

/// プラットフォームに応じた解読器を生成する。
///
/// [loadSolverScripts] は検証済みの EJS ソルバー（lib / core）を返す。
SignatureDecipherer createSignatureDecipherer({
  required Future<({String lib, String core})> Function() loadSolverScripts,
}) {
  return impl.createSignatureDecipherer(loadSolverScripts: loadSolverScripts);
}
