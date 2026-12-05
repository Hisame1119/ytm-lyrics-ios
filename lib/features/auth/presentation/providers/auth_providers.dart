import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ytm/domain/ytm_models.dart';
import '../../../ytm/presentation/providers/ytm_providers.dart';
import '../../data/auth_credential_store.dart';
import '../../domain/auth_models.dart';

/// プラットフォームに適した認証ストアプロバイダ。
final authCredentialStoreProvider = Provider<AuthCredentialStore>((ref) {
  return createAuthCredentialStore();
});

/// Google / YouTube Music 認証状態およびログイン・ログアウト操作を担うコントローラ。
class AuthController extends Notifier<YtmAuthState> {
  late AuthCredentialStore _store;

  @override
  YtmAuthState build() {
    _store = ref.watch(authCredentialStoreProvider);
    unawaited(_loadInitialCredentials());
    return const YtmAuthState(isLoading: true);
  }

  Future<void> _loadInitialCredentials() async {
    try {
      final creds = await _store.load();
      if (!ref.mounted) return;
      state = YtmAuthState(credentials: creds, isLoading: false);
      if (creds != null &&
          creds.isValid &&
          (creds.accountName?.isEmpty ?? true)) {
        unawaited(_refreshProfileSilently(creds));
      }
    } catch (_) {
      if (!ref.mounted) return;
      state = const YtmAuthState(isLoading: false);
    }
  }

  Future<void> _refreshProfileSilently(YtmAuthCredentials creds) async {
    try {
      final info = await ref
          .read(ytmInnerTubeClientProvider)
          .fetchAccountInfo(overrideCredentials: creds);
      if (!ref.mounted || info == null) return;
      final updated = creds.copyWith(
        accountName: info.name,
        accountHandle: info.handle,
        avatarUrl: info.avatarUrl,
      );
      await _store.save(updated);
      if (!ref.mounted) return;
      state = state.copyWith(credentials: updated);
    } catch (_) {
      // プロフィール取得失敗時は既存 Cookie をそのまま維持する
    }
  }

  /// 取得または入力された Cookie ヘッダ文字列を用いてサインインする。
  Future<bool> signInWithCookieHeader(String rawCookie) async {
    final parsed = YtmAuthCredentials.parseFromCookieHeader(rawCookie);
    if (parsed == null) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '有効な SAPISID Cookie が含まれていません',
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearErrorMessage: true);
    YtmAccountInfo? info;
    try {
      info = await ref
          .read(ytmInnerTubeClientProvider)
          .fetchAccountInfo(overrideCredentials: parsed);
    } catch (_) {
      // アカウント情報取得に失敗しても SAPISID 自体が有効なら保存して継続する
    }

    if (!ref.mounted) return false;
    final finalCreds = info == null
        ? parsed
        : parsed.copyWith(
            accountName: info.name,
            accountHandle: info.handle,
            avatarUrl: info.avatarUrl,
          );

    await _store.save(finalCreds);
    if (!ref.mounted) return false;
    state = YtmAuthState(credentials: finalCreds, isLoading: false);
    _invalidateYtmFeeds();
    return true;
  }

  Future<void> signOut() async {
    await _store.clear();
    if (!ref.mounted) return;
    state = const YtmAuthState(credentials: null, isLoading: false);
    _invalidateYtmFeeds();
  }

  void _invalidateYtmFeeds() {
    ref.invalidate(ytmHomeShelvesProvider);
    ref.invalidate(ytmAccountLibraryProvider);
    ref.invalidate(ytmAccountLikedSongsProvider);
  }
}

final authControllerProvider = NotifierProvider<AuthController, YtmAuthState>(
  AuthController.new,
);
