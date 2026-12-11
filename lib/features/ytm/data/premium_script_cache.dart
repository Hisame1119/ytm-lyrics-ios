import 'premium_script_cache_stub.dart'
    if (dart.library.io) 'premium_script_cache_io.dart'
    as impl;

/// Premium 経路で使う外部スクリプト（EJS ソルバー／プレイヤー）の
/// 永続キャッシュ。
///
/// ソルバーはバージョン固定＋ハッシュ検証済みの内容のみ保存し、
/// 有効期限は持たない。プレイヤーは取得時刻を持ち、有効期限を
/// 超えたら呼び出し側が再取得する。破損・読み取り失敗は
/// キャッシュなしとして扱う。
abstract interface class PremiumScriptCache {
  /// 保存済みテキストを読む。なければ null。
  Future<String?> read(String name);

  /// テキストを保存する。失敗しても例外を投げない。
  Future<void> write(String name, String contents);

  /// 保存済みテキストを破棄する。
  Future<void> delete(String name);

  /// 保存済みエントリ名の一覧（旧キャッシュ掃除用）。
  Future<List<String>> listNames();
}

/// プラットフォームに応じたキャッシュを生成する。
PremiumScriptCache createPremiumScriptCache() {
  return impl.createPremiumScriptCache();
}
