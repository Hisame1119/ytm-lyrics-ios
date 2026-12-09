import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../app/ui_motion.dart';
import '../../domain/auth_models.dart';
import '../providers/auth_providers.dart';
import 'ytm_webview_login_screen.dart';

Widget buildPlatformLoginScreen(BuildContext context) {
  final useNativeWebView =
      !Platform.environment.containsKey('FLUTTER_TEST') &&
      (Platform.isIOS || Platform.isAndroid);
  if (!useNativeWebView) {
    return const YtmManualCookieLoginBody();
  }
  return const _NativeYtmWebViewLoginPage();
}

class _NativeYtmWebViewLoginPage extends ConsumerStatefulWidget {
  const _NativeYtmWebViewLoginPage();

  @override
  ConsumerState<_NativeYtmWebViewLoginPage> createState() =>
      _NativeYtmWebViewLoginPageState();
}

class _NativeYtmWebViewLoginPageState
    extends ConsumerState<_NativeYtmWebViewLoginPage> {
  static const MethodChannel _cookieChannel = MethodChannel(
    'ytm_lyrics_ios/wkwebview_cookies',
  );
  static final Uri _loginUri = Uri.parse(
    'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F',
  );
  static const String _iosSafariUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_3_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1';

  late final WebViewController _webController;
  double _progress = 0.0;
  bool _finishing = false;
  bool _manualFallback = false;

  @override
  void initState() {
    super.initState();
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) {
              setState(() => _progress = p / 100.0);
            }
          },
          onPageFinished: (url) {
            final uri = Uri.tryParse(url);
            if (uri != null && uri.host.contains('music.youtube.com')) {
              unawaited(_tryCaptureCookies(silent: true));
            }
          },
        ),
      );
    unawaited(_initializeWebView());
  }

  Future<void> _initializeWebView() async {
    if (Platform.isIOS) {
      await _webController.setUserAgent(_iosSafariUserAgent);
    }
    if (!mounted) return;
    await _webController.loadRequest(_loginUri);
  }

  Future<String?> _readCombinedCookies() async {
    String? nativeCookies;
    if (Platform.isIOS) {
      try {
        nativeCookies = await _cookieChannel.invokeMethod<String>(
          'getYouTubeCookies',
        );
      } catch (_) {}
    }

    String? jsCookies;
    try {
      final result = await _webController.runJavaScriptReturningResult(
        'document.cookie',
      );
      jsCookies = result.toString();
    } catch (_) {}

    if (nativeCookies != null &&
        YtmAuthCredentials.parseFromCookieHeader(nativeCookies) != null) {
      return nativeCookies;
    }
    if (jsCookies != null &&
        YtmAuthCredentials.parseFromCookieHeader(jsCookies) != null) {
      return jsCookies;
    }
    return nativeCookies ?? jsCookies;
  }

  Future<void> _tryCaptureCookies({required bool silent}) async {
    if (_finishing) return;
    _finishing = true;
    try {
      final rawCookies = await _readCombinedCookies();
      if (!mounted) return;
      if (rawCookies == null ||
          YtmAuthCredentials.parseFromCookieHeader(rawCookies) == null) {
        if (!silent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'YouTube Music へのログインがまだ完了していません。ホーム画面が表示されたあと「完了」を押してください。',
              ),
            ),
          );
        }
        return;
      }

      final ok = await ref
          .read(authControllerProvider.notifier)
          .signInWithCookieHeader(rawCookies);
      if (mounted && ok) {
        Navigator.of(context).pop(true);
      }
    } finally {
      _finishing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmoothContentSwitcher(
      alignment: Alignment.topCenter,
      child: _manualFallback
          ? const YtmManualCookieLoginBody(key: ValueKey('manual_cookie_login'))
          : Scaffold(
              key: const ValueKey('webview_login'),
              appBar: AppBar(
                title: const Text('Google でログイン'),
                actions: [
                  TextButton(
                    onPressed: () => setState(() => _manualFallback = true),
                    child: const Text('Cookie手入力'),
                  ),
                  FilledButton(
                    onPressed: () =>
                        unawaited(_tryCaptureCookies(silent: false)),
                    child: const Text('完了'),
                  ),
                  const SizedBox(width: 8),
                ],
                bottom: _progress > 0 && _progress < 1
                    ? PreferredSize(
                        preferredSize: const Size.fromHeight(2),
                        child: LinearProgressIndicator(value: _progress),
                      )
                    : null,
              ),
              body: WebViewWidget(controller: _webController),
            ),
    );
  }
}
