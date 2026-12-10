import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'unison_crypto.dart';
import 'unison_identity_models.dart';
import 'unison_identity_store.dart';

class _WebUnisonIdentityStore implements UnisonIdentityStore {
  static const String _identityKey = 'ytm_unison_identity_v1';
  static const String _registeredKey = 'ytm_unison_identity_registered_v1';

  @override
  Future<UnisonKeyIdentity?> loadIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_identityKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const FormatException('保存済みの Unison ID の読み込みに失敗しました');
    }
    if (decoded is! Map) {
      throw const FormatException('保存済みの Unison ID の形式が不正です');
    }
    final identity = UnisonKeyIdentity.fromStorageJson(
      Map<String, dynamic>.from(decoded),
    );
    if (!UnisonCrypto.isValidIdentity(identity)) {
      throw const FormatException('保存済みの Unison ID が破損しています');
    }
    return identity;
  }

  @override
  Future<void> saveIdentity(UnisonKeyIdentity identity) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_identityKey, jsonEncode(identity.toStorageJson()));
  }

  @override
  Future<bool> isKeyRegistered() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_registeredKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setKeyRegistered(bool registered) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_registeredKey, registered);
    } catch (_) {}
  }
}

UnisonIdentityStore createPlatformUnisonIdentityStore() =>
    _WebUnisonIdentityStore();
