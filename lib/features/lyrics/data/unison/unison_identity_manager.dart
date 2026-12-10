import 'dart:async';
import 'dart:convert';

import 'unison_crypto.dart';
import 'unison_identity_models.dart';
import 'unison_identity_store.dart';

/// Unison ECDSA P-256 鍵ペアの生成・キャッシュ・インポート/エクスポートを直列管理する。
class UnisonIdentityManager {
  UnisonIdentityManager({UnisonIdentityStore? store})
    : _store = store ?? createDefaultUnisonIdentityStore();

  final UnisonIdentityStore _store;

  Future<UnisonKeyIdentity>? _cachedIdentityFuture;
  int _importGeneration = 0;
  Future<void> _commitQueue = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _commitQueue = _commitQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// すでに保存済みの `keyId` のみを返す（未生成時に新規作成しない。読み取り失敗時は null）。
  Future<String?> getStoredKeyId() async {
    try {
      final existing = await _store.loadIdentity();
      return existing?.keyId;
    } catch (_) {
      return null;
    }
  }

  /// 保存済み ID を返す。未作成なら新規 ECDSA P-256 鍵ペアを生成して永続化する。
  Future<UnisonKeyIdentity> getOrCreateIdentity() {
    final cached = _cachedIdentityFuture;
    if (cached != null) return cached;
    late final Future<UnisonKeyIdentity> pending;
    pending = _loadOrCreate().catchError((Object e, StackTrace st) {
      if (identical(_cachedIdentityFuture, pending)) {
        _cachedIdentityFuture = null;
      }
      Error.throwWithStackTrace(e, st);
    });
    _cachedIdentityFuture = pending;
    return pending;
  }

  Future<UnisonKeyIdentity> _loadOrCreate() async {
    final startGen = _importGeneration;
    bool importedMeanwhile() => _importGeneration != startGen;

    final stored = await _store.loadIdentity();
    if (importedMeanwhile()) return getOrCreateIdentity();
    if (stored != null) return stored;

    final generated = UnisonCrypto.generateKeyIdentity();
    final saved = await _serialized<UnisonKeyIdentity>(() async {
      if (importedMeanwhile()) {
        return (await _store.loadIdentity()) ?? generated;
      }
      final storedMeanwhile = await _store.loadIdentity();
      if (storedMeanwhile != null) {
        return storedMeanwhile;
      }
      await _store.saveIdentity(generated);
      await _store.setKeyRegistered(false);
      return generated;
    });
    if (importedMeanwhile()) return getOrCreateIdentity();
    return saved;
  }

  Future<bool> isKeyRegistered() => _store.isKeyRegistered();

  Future<void> markKeyRegistered({String? expectedKeyId}) async {
    await _serialized<void>(() async {
      if (expectedKeyId != null) {
        final current = await _store.loadIdentity();
        if (current?.keyId != expectedKeyId) return;
      }
      await _store.setKeyRegistered(true);
    });
  }

  Future<void> clearKeyRegistered({String? expectedKeyId}) async {
    await _serialized<void>(() async {
      if (expectedKeyId != null) {
        final current = await _store.loadIdentity();
        if (current?.keyId != expectedKeyId) return;
      }
      await _store.setKeyRegistered(false);
    });
  }

  /// ペイロードへ署名済みエンベロープを作成する。
  Future<UnisonSignedEnvelope> signPayload(
    Map<String, dynamic> data, {
    int? timestamp,
    String? nonce,
  }) async {
    final identity = await getOrCreateIdentity();
    return UnisonCrypto.signPayload(
      identity,
      data,
      timestamp: timestamp,
      nonce: nonce,
    );
  }

  /// BetterLyrics 拡張互換の JSON 文字列へエクスポートする。
  Future<String> exportIdentityJson() async {
    final identity = await getOrCreateIdentity();
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(identity.toExportJson());
  }

  /// BetterLyrics 拡張互換 JSON を検証して永続化する。
  Future<UnisonKeyIdentity> importIdentityJson(String rawJson) async {
    final validated = UnisonCrypto.parseAndValidateExportJson(rawJson);
    _importGeneration++;
    final committed = _serialized<UnisonKeyIdentity>(() async {
      await _store.saveIdentity(validated);
      await _store.setKeyRegistered(false);
      return validated;
    });
    _cachedIdentityFuture = committed;
    try {
      return await committed;
    } catch (_) {
      if (identical(_cachedIdentityFuture, committed)) {
        _cachedIdentityFuture = null;
      }
      rethrow;
    }
  }
}
