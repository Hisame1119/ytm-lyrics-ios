import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/auth_models.dart';
import 'auth_credential_store.dart';

class _IoSecureAuthCredentialStore implements AuthCredentialStore {
  _IoSecureAuthCredentialStore()
    : _secureStorage = const FlutterSecureStorage(
        iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
      );

  static const String _storageKey = 'ytm_auth_credentials_v1';
  final FlutterSecureStorage _secureStorage;

  bool get _useKeychain =>
      !Platform.environment.containsKey('FLUTTER_TEST') &&
      (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

  @override
  Future<YtmAuthCredentials?> load() async {
    try {
      final String? raw;
      if (_useKeychain) {
        raw = await _secureStorage.read(key: _storageKey);
      } else {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString(_storageKey);
      }
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final creds = YtmAuthCredentials.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      return creds.isValid ? creds : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(YtmAuthCredentials credentials) async {
    final encoded = jsonEncode(credentials.toJson());
    if (_useKeychain) {
      await _secureStorage.write(key: _storageKey, value: encoded);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, encoded);
  }

  @override
  Future<void> clear() async {
    if (_useKeychain) {
      await _secureStorage.delete(key: _storageKey);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}

AuthCredentialStore createPlatformAuthStore() => _IoSecureAuthCredentialStore();
