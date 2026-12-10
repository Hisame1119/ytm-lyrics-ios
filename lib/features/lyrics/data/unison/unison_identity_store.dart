import 'unison_identity_models.dart';
import 'unison_identity_store_io.dart'
    if (dart.library.js_interop) 'unison_identity_store_web.dart';

/// BetterLyrics / Unison クライアント鍵ペアの永続化インターフェース。
abstract class UnisonIdentityStore {
  Future<UnisonKeyIdentity?> loadIdentity();

  Future<void> saveIdentity(UnisonKeyIdentity identity);

  Future<bool> isKeyRegistered();

  Future<void> setKeyRegistered(bool registered);
}

UnisonIdentityStore createDefaultUnisonIdentityStore() =>
    createPlatformUnisonIdentityStore();
