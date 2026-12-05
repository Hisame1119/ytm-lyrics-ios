import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/auth_models.dart';
import '../providers/auth_providers.dart';
import 'ytm_webview_login_stub.dart'
    if (dart.library.io) 'ytm_webview_login_io.dart';

/// Google / YouTube Music アカウントログイン画面。
///
/// iOS / Android 実機ではアプリ内 WebView からログインして Cookie を取得し、
/// Web / デスクトップ環境ではガイド付き Cookie 貼り付けフォームを表示する。
class YtmWebViewLoginScreen extends StatelessWidget {
  const YtmWebViewLoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return buildPlatformLoginScreen(context);
  }
}

/// Web / デスクトップおよびフォールバック向けの Cookie 貼り付けログインビュー。
class YtmManualCookieLoginBody extends ConsumerStatefulWidget {
  const YtmManualCookieLoginBody({super.key});

  @override
  ConsumerState<YtmManualCookieLoginBody> createState() =>
      _YtmManualCookieLoginBodyState();
}

class _YtmManualCookieLoginBodyState
    extends ConsumerState<YtmManualCookieLoginBody> {
  final TextEditingController _cookieController = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;

  @override
  void dispose() {
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final raw = _cookieController.text.trim();
    if (YtmAuthCredentials.parseFromCookieHeader(raw) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('SAPISID または __Secure-3PAPISID を含む Cookie を入力してください'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    final ok = await ref
        .read(authControllerProvider.notifier)
        .signInWithCookieHeader(raw);
    if (!mounted) return;
    setState(() => _submitting = false);
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      final err =
          ref.read(authControllerProvider).errorMessage ?? 'ログインに失敗しました';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = YtmAuthCredentials.parseFromCookieHeader(
      _cookieController.text,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('YouTube Music アカウント連携')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cookie を使ったログイン手順',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '1. ブラウザで https://music.youtube.com にログインします。\n'
                  '2. 開発者ツールの Network タブで任意のリクエスト（例: browse）を開き、Cookie ヘッダ値全体をコピーします。\n'
                  '3. 下の欄へ貼り付けて「連携する」を押します（SAPISID と認証 Cookie が端末内に安全保存されます）。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.78),
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _cookieController,
            obscureText: _obscure,
            maxLines: _obscure ? 1 : 4,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'YouTube Music Cookie ヘッダ',
              hintText: 'SAPISID=...; __Secure-3PAPISID=...; SID=...',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _obscure ? '表示する' : '隠す',
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                parsed != null
                    ? Icons.check_circle_rounded
                    : Icons.info_outline_rounded,
                size: 16,
                color: parsed != null
                    ? const Color(0xFF4ADE80)
                    : Colors.white.withValues(alpha: 0.56),
              ),
              const SizedBox(width: 6),
              Text(
                parsed != null
                    ? 'SAPISID を検出しました'
                    : 'SAPISID / __Secure-3PAPISID を待機中',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: parsed != null
                      ? const Color(0xFF4ADE80)
                      : Colors.white.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: (_submitting || parsed == null) ? null : _submit,
            icon: _submitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.login_rounded),
            label: const Text('YouTube Music と連携する'),
          ),
        ],
      ),
    );
  }
}
