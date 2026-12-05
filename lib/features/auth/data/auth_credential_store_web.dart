import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/auth_models.dart';
import 'auth_credential_store.dart';

class _WebAuthCredentialStore implements AuthCredentialStore {
  static const String _storageKey = 'ytm_auth_credentials_v1';

  @override
  Future<YtmAuthCredentials?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(credentials.toJson()));
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}

AuthCredentialStore createPlatformAuthStore() => _WebAuthCredentialStore();
