import '../domain/auth_models.dart';
import 'auth_credential_store_stub.dart'
    if (dart.library.js_interop) 'auth_credential_store_web.dart'
    if (dart.library.io) 'auth_credential_store_io.dart';

/// プラットフォーム別に認証情報（Cookie / SAPISID）を永続化するストア。
abstract interface class AuthCredentialStore {
  Future<YtmAuthCredentials?> load();

  Future<void> save(YtmAuthCredentials credentials);

  Future<void> clear();
}

/// 実行環境に適した [AuthCredentialStore] を生成する。
AuthCredentialStore createAuthCredentialStore() => createPlatformAuthStore();
