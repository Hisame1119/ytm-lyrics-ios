import 'premium_script_cache.dart';

/// Web 等、ファイルキャッシュを使わない環境向けの実装。
class _MemoryPremiumScriptCache implements PremiumScriptCache {
  final Map<String, String> _entries = {};

  @override
  Future<String?> read(String name) async => _entries[name];

  @override
  Future<void> write(String name, String contents) async {
    _entries[name] = contents;
  }

  @override
  Future<void> delete(String name) async {
    _entries.remove(name);
  }

  @override
  Future<List<String>> listNames() async => _entries.keys.toList();
}

PremiumScriptCache createPremiumScriptCache() {
  return _MemoryPremiumScriptCache();
}
