import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/dio_provider.dart';
import '../../../ytm/domain/ytm_models.dart';
import '../../../ytm/presentation/providers/ytm_providers.dart';
import '../../data/auth_credential_store.dart';
import '../../data/web_server_auth_client.dart';
import '../../domain/auth_models.dart';

/// プラットフォームに適した認証ストアプロバイダ。
final authCredentialStoreProvider = Provider<AuthCredentialStore>((ref) {
  return createAuthCredentialStore();
});

/// Web 版のローカルプロキシ認証連携クライアントプロバイダ。
final webServerAuthClientProvider = Provider<WebServerAuthClient>((ref) {
  return WebServerAuthClient(dio: ref.watch(dioProvider));
});

/// Google / YouTube Music 認証状態およびログイン・ログアウト操作を担うコントローラ。
class AuthController extends Notifier<YtmAuthState> {
  late AuthCredentialStore _store;
  late WebServerAuthClient _webAuth;

  @override
  YtmAuthState build() {
    _store = ref.watch(authCredentialStoreProvider);
    _webAuth = ref.watch(webServerAuthClientProvider);
    unawaited(_loadInitialCredentials());
    return const YtmAuthState(isLoading: true);
  }

  YtmAuthCredentials _credsFromServerStatus(WebServerAuthStatus status) {
    return YtmAuthCredentials(
      rawCookie: '',
      sapisid: '',
      savedAt: status.savedAt ?? DateTime.now().toUtc(),
      accountName: status.accountName,
      accountHandle: status.accountHandle,
      avatarUrl: status.avatarUrl,
      isServerManaged: true,
    );
  }

  Future<void> _loadInitialCredentials() async {
    try {
      final serverStatus = await _webAuth.fetchSession();
      if (!ref.mounted) return;
      if (serverStatus.available && serverStatus.signedIn) {
        final serverCreds = _credsFromServerStatus(serverStatus);
        state = YtmAuthState(credentials: serverCreds, isLoading: false);
        _invalidateYtmFeeds();
        if (serverCreds.accountName?.isEmpty ?? true) {
          unawaited(_refreshProfileSilently(serverCreds));
        }
        return;
      }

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

  /// PC サーバ側の最新認証状態を取得し、サインイン状態の変化があれば同期する。
  Future<WebServerAuthStatus> refreshServerSession() async {
    final status = await _webAuth.fetchSession();
    if (!ref.mounted || !status.available) {
      return status;
    }

    final prevCreds = state.credentials;
    if (status.signedIn) {
      final nextCreds = _credsFromServerStatus(status);
      final changed =
          prevCreds == null ||
          !prevCreds.isServerManaged ||
          prevCreds.accountName != nextCreds.accountName ||
          prevCreds.accountHandle != nextCreds.accountHandle;
      state = YtmAuthState(credentials: nextCreds, isLoading: false);
      if (changed) {
        _invalidateYtmFeeds();
      }
    } else if (prevCreds?.isServerManaged == true) {
      state = const YtmAuthState(credentials: null, isLoading: false);
      _invalidateYtmFeeds();
    }
    return status;
  }

  /// PC ブラウザで Google ログインウィンドウを開く。
  Future<WebServerAuthStatus> startPcBrowserLogin() async {
    final status = await _webAuth.startPcBrowserLogin();
    if (!ref.mounted) return status;
    if (status.pcLoginStatus == 'error' && status.pcLoginMessage != null) {
      state = state.copyWith(errorMessage: status.pcLoginMessage);
    } else {
      state = state.copyWith(clearErrorMessage: true);
    }
    return status;
  }

  /// 起動中の PC ブラウザログインをキャンセルする。
  Future<WebServerAuthStatus> cancelPcBrowserLogin() async {
    return _webAuth.cancelPcBrowserLogin();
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
      if (!updated.isServerManaged) {
        await _store.save(updated);
      }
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
    if (_webAuth.isEnabled) {
      unawaited(_webAuth.saveCookieToServer(finalCreds.rawCookie));
    }
    if (!ref.mounted) return false;
    state = YtmAuthState(credentials: finalCreds, isLoading: false);
    _invalidateYtmFeeds();
    return true;
  }

  Future<void> signOut() async {
    await _store.clear();
    await _webAuth.clearServerSession();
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
