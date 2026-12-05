import '../domain/auth_models.dart';
import 'auth_credential_store.dart';

class _InMemoryAuthCredentialStore implements AuthCredentialStore {
  YtmAuthCredentials? _cached;

  @override
  Future<YtmAuthCredentials?> load() async => _cached;

  @override
  Future<void> save(YtmAuthCredentials credentials) async {
    _cached = credentials;
  }

  @override
  Future<void> clear() async {
    _cached = null;
  }
}

AuthCredentialStore createPlatformAuthStore() => _InMemoryAuthCredentialStore();
