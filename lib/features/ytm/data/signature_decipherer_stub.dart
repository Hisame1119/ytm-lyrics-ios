import 'signature_decipherer.dart';

/// Web 等、組み込み JS エンジンを使わない環境向けの解読器。
class _UnsupportedSignatureDecipherer implements SignatureDecipherer {
  @override
  Future<String?> prepare({
    required String playerId,
    required String playerJs,
  }) async {
    return null;
  }

  @override
  Future<bool> preparePreprocessed({
    required String playerId,
    required String preprocessed,
  }) async {
    return false;
  }

  @override
  void reset() {}

  @override
  Future<DecipherResult?> decipher({
    required String playerId,
    required String playerJs,
    required String sigChallenge,
    required String nChallenge,
  }) async {
    return null;
  }
}

SignatureDecipherer createSignatureDecipherer({
  required Future<({String lib, String core})> Function() loadSolverScripts,
}) {
  return _UnsupportedSignatureDecipherer();
}
