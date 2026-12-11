import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/ui_motion.dart';
import '../../../auth/domain/auth_models.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../downloads/presentation/providers/download_providers.dart';
import '../../../lyrics/presentation/providers/lyrics_providers.dart';
import '../../../lyrics/presentation/providers/unison_community_provider.dart';
import '../../../player/presentation/providers/player_overlay_provider.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../../translation/domain/translation_models.dart';
import '../../../update/presentation/providers/update_providers.dart';
import '../../../ytm/presentation/widgets/ytm_artwork.dart';
import '../providers/audio_quality_provider.dart';

/// アカウント連携・翻訳/音訳設定・キャッシュ管理・フレーム計測・ライセンス画面。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _cachedCount = 0;
  bool _clearingCache = false;
  bool _clearingDownloads = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshCacheCount());
  }

  Future<void> _refreshCacheCount() async {
    final count = await ref.read(lyricsCacheStoreProvider).count();
    if (mounted) {
      setState(() => _cachedCount = count);
    }
  }

  Future<void> _clearCaches() async {
    if (_clearingCache) return;
    setState(() => _clearingCache = true);
    try {
      await ref.read(lyricsRepositoryProvider).clearAllCaches();
      await ref.read(lyricsTranslationServiceProvider).clearCache();
      await _refreshCacheCount();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('歌詞・翻訳キャッシュを消去しました')));
      }
    } finally {
      if (mounted) {
        setState(() => _clearingCache = false);
      }
    }
  }

  Future<void> _clearDownloads() async {
    if (_clearingDownloads) return;
    setState(() => _clearingDownloads = true);
    try {
      await ref.read(downloadControllerProvider.notifier).clearAllDownloads();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('オフラインダウンロードをすべて削除しました')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('オフラインダウンロードの削除に失敗しました: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _clearingDownloads = false);
      }
    }
  }

  Future<void> _showCookieDialog() async {
    final controller = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    final rawCookie = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF17171F),
          title: const Text('Cookie ヘッダでサインイン'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'YouTube Music のリクエストに含まれる Cookie 文字列（SAPISID または __Secure-3PAPISID を含む値）を貼り付けてください。端末内のみに保存されます。',
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                obscureText: true,
                decoration: const InputDecoration(
                  hintText: 'SAPISID=...; SID=...;',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('サインイン'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (rawCookie == null || rawCookie.isEmpty || !mounted) {
      return;
    }

    if (YtmAuthCredentials.parseFromCookieHeader(rawCookie) == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('SAPISID / __Secure-3PAPISID が見つかりません')),
      );
      return;
    }

    final ok = await ref
        .read(authControllerProvider.notifier)
        .signInWithCookieHeader(rawCookie);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'YouTube Music アカウントと連携しました'
              : (ref.read(authControllerProvider).errorMessage ??
                    'サインインに失敗しました'),
        ),
      ),
    );
  }

  Future<void> _openUnisonWebsite() async {
    final uri = Uri.tryParse('https://unison.betterlyrics.org/');
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _exportUnisonIdentity() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final exportedJson = await ref
          .read(unisonCommunityProvider.notifier)
          .exportIdentityJson();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            scrollable: true,
            backgroundColor: const Color(0xFF17171F),
            title: const Text('BetterLyrics / Unison ID エクスポート'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'BetterLyrics ブラウザ拡張と互換性のある JSON です。秘密鍵が含まれるため、第三者には共有しないでください。',
                    style: TextStyle(fontSize: 12, color: Color(0xFFFBBF24)),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 200),
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        exportedJson,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('閉じる'),
              ),
              FilledButton.icon(
                key: const Key('settings_unison_copy_json_btn'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: exportedJson));
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Unison ID（JSON）をクリップボードにコピーしました'),
                    ),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('コピー'),
              ),
            ],
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Unison ID のエクスポートに失敗しました: $e')),
      );
    }
  }

  Future<void> _importUnisonIdentity() async {
    final messenger = ScaffoldMessenger.of(context);
    final rawJson = await showDialog<String>(
      context: context,
      builder: (_) => const _UnisonIdentityImportDialog(),
    );

    if (rawJson == null || rawJson.isEmpty || !mounted) return;
    try {
      final newKeyId = await ref
          .read(unisonCommunityProvider.notifier)
          .importIdentityJson(rawJson);
      if (!mounted) return;
      final shortId = newKeyId.length > 16
          ? '${newKeyId.substring(0, 8)}…${newKeyId.substring(newKeyId.length - 8)}'
          : newKeyId;
      messenger.showSnackBar(
        SnackBar(content: Text('Unison ID（$shortId）をインポートしました')),
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Unison ID のインポートに失敗しました: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final downloadsState = ref.watch(downloadControllerProvider);
    final unisonState = ref.watch(unisonCommunityProvider);
    final settings = ref.watch(lyricsSettingsProvider);
    final audioQuality = ref.watch(audioQualityProvider);
    final notifier = ref.read(lyricsSettingsProvider.notifier);
    final hasTrack = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack != null),
    );
    final bottomInset =
        PlayerArtworkLayout.floatingBottomInset(
          isMainTabRoute: false,
          hasTrack: hasTrack,
        ) +
        MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '設定・アカウント',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset),
        children: [
          _SectionCard(
            title: 'YouTube Music アカウント',
            children: [
              AnimatedSize(
                duration: AppMotion.medium,
                curve: AppMotion.standard,
                alignment: Alignment.topCenter,
                child: SmoothContentSwitcher(
                  alignment: Alignment.topCenter,
                  child: KeyedSubtree(
                    key: ValueKey<bool>(authState.isSignedIn),
                    child: authState.isSignedIn
                        ? Row(
                            children: [
                              YtmArtwork(
                                artworkUrl: authState.credentials?.avatarUrl,
                                size: 44,
                                borderRadius: BorderRadius.circular(22),
                                fallbackIcon: Icons.person_rounded,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      authState
                                                  .credentials
                                                  ?.accountName
                                                  ?.isNotEmpty ==
                                              true
                                          ? authState.credentials!.accountName!
                                          : 'YouTube Music 連携済み',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                    if (authState
                                            .credentials
                                            ?.accountHandle
                                            ?.isNotEmpty ==
                                        true)
                                      Text(
                                        authState.credentials!.accountHandle!,
                                        style: const TextStyle(
                                          color: Colors.white60,
                                          fontSize: 12,
                                        ),
                                      ),
                                    if (authState
                                            .credentials
                                            ?.isServerManaged ==
                                        true)
                                      Container(
                                        margin: const EdgeInsets.only(top: 4),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF4ADE80)
                                              .withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: const Text(
                                          'PC サーバ連携中',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF4ADE80),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: () => ref
                                    .read(authControllerProvider.notifier)
                                    .signOut(),
                                child: const Text('ログアウト'),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'ログインするとライブラリ・いいね済み楽曲・高評価操作を YouTube Music と同期できます。',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.white70,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    onPressed: () =>
                                        context.push('/auth/login'),
                                    icon: const Icon(
                                      Icons.login_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Google でログイン'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _showCookieDialog,
                                    icon: const Icon(
                                      Icons.key_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Cookie を貼り付け'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                  ),
                ),
              ),
              if (authState.errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  authState.errorMessage!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFF87171),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: '音質',
            children: [
              const Text(
                '再生・ダウンロードの音質',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                kIsWeb ? 'Web 版は通常音質で再生します。高音質はアプリ版（Premium アカウント）で利用できます。' : '高音質は Premium アカウントで約256kbps になります。取得できない場合は自動で通常音質に切り替わります。',
                style: const TextStyle(fontSize: 11.5, color: Colors.white60),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('高音質（Premium）'),
                    selected: audioQuality == AudioQuality.high,
                    onSelected: kIsWeb
                        ? null
                        : (selected) {
                            if (!selected) return;
                            unawaited(
                              ref
                                  .read(audioQualityProvider.notifier)
                                  .setQuality(AudioQuality.high),
                            );
                          },
                  ),
                  ChoiceChip(
                    label: const Text('通常'),
                    selected: audioQuality == AudioQuality.normal,
                    onSelected: kIsWeb
                        ? null
                        : (selected) {
                            if (!selected) return;
                            unawaited(
                              ref
                                  .read(audioQualityProvider.notifier)
                                  .setQuality(AudioQuality.normal),
                            );
                          },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: '歌詞・対訳・ローマ字設定',
            children: [
              const Text(
                '優先する歌詞対訳の言語',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              const Text(
                '自動翻訳は使わず、歌詞に付属する対訳を採用します（複数言語がある場合は選択言語を優先）。',
                style: TextStyle(fontSize: 11.5, color: Colors.white60),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final lang in TranslationTargetLanguage.values)
                    ChoiceChip(
                      label: Text(lang.label),
                      selected: settings.targetLanguage == lang,
                      onSelected: (selected) async {
                        if (!selected) return;
                        await notifier.setTargetLanguage(lang);
                        unawaited(
                          ref
                              .read(playerControllerProvider.notifier)
                              .refreshCurrentLyricsEnhancement(),
                        );
                      },
                    ),
                ],
              ),
              const Divider(height: 24, color: Colors.white12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('自動ローマ字・音訳を有効化'),
                subtitle: const Text('日本語かな変換と外国語発音ガイドを補完します'),
                value: settings.autoTransliterate,
                onChanged: (_) {
                  notifier.toggleAutoTransliterate();
                  unawaited(
                    ref
                        .read(playerControllerProvider.notifier)
                        .refreshCurrentLyricsEnhancement(),
                  );
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('対訳を表示'),
                subtitle: const Text('歌詞データに付属する対訳を表示します'),
                value: settings.showTranslation,
                onChanged: (_) => notifier.toggleTranslation(),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('読み仮名・ローマ字を表示'),
                value: settings.showTransliteration,
                onChanged: (_) => notifier.toggleTransliteration(),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('省電力モード'),
                subtitle: const Text('背景ぼかし・グロー演出を軽量化します'),
                value: settings.lowPowerMode,
                onChanged: (_) => notifier.toggleLowPowerMode(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'キャッシュ・パフォーマンス計測',
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '端末内歌詞キャッシュ',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '保存済み: $_cachedCount 曲（最大 60 曲 LRU）',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _clearingCache ? null : _clearCaches,
                    child: _clearingCache
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('消去'),
                  ),
                ],
              ),
              const Divider(height: 20, color: Colors.white12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'オフラインダウンロード',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '保存済み: ${downloadsState.count} 曲（${downloadsState.formattedTotalSize}）',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    key: const Key('settings_clear_downloads_btn'),
                    onPressed: (_clearingDownloads || downloadsState.count == 0)
                        ? null
                        : _clearDownloads,
                    child: _clearingDownloads
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('すべて削除'),
                  ),
                ],
              ),
              const Divider(height: 20, color: Colors.white12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('フレームタイミング計測（FPS / UI / GPU）'),
                subtitle: const Text('画面上部に直近 30 フレームの描画負荷を表示します'),
                value: settings.showPerformanceOverlay,
                onChanged: (_) => notifier.togglePerformanceOverlay(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'BetterLyrics / Unison ID',
            children: [
              const Text(
                'Unison 歌詞への投票・歌詞リクエスト・問題報告に使う匿名 ECDSA P-256 鍵ペアです。BetterLyrics ブラウザ拡張と JSON 形式で相互に引き継げます。',
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '現在の Key ID',
                          style: TextStyle(fontSize: 12, color: Colors.white60),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          unisonState.shortKeyId ??
                              '未生成（初回投票・リクエスト・エクスポート時に自動作成）',
                          key: const Key('settings_unison_key_id_text'),
                          style: TextStyle(
                            fontFamily: unisonState.shortKeyId != null
                                ? 'monospace'
                                : null,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (unisonState.keyId != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color:
                            (unisonState.isKeyRegistered
                                    ? const Color(0xFF4ADE80)
                                    : const Color(0xFF93C5FD))
                                .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        unisonState.isKeyRegistered
                            ? 'Unison 登録済み'
                            : 'ローカル作成済み',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: unisonState.isKeyRegistered
                              ? const Color(0xFF4ADE80)
                              : const Color(0xFF93C5FD),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('settings_unison_export_btn'),
                    onPressed: unisonState.isLoadingIdentity
                        ? null
                        : _exportUnisonIdentity,
                    icon: const Icon(Icons.upload_file_rounded, size: 17),
                    label: const Text('ID をエクスポート'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('settings_unison_import_btn'),
                    onPressed: unisonState.isLoadingIdentity
                        ? null
                        : _importUnisonIdentity,
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text('ID をインポート'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'ライセンス・帰属表示',
            children: [
              const _VersionLine(),
              const SizedBox(height: 8),
              const Text(
                'Kotone は MIT License の下で開発されているオープンソース・クライアントです。',
                style: TextStyle(fontSize: 12.5, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              const Text(
                '最優先歌詞プロバイダとして利用する Unison には Unison Community License が適用されます（個人利用・非営利・OSS 限定）。歌詞表示画面の末尾に Unison および投稿キュレーターのクレジットを表示しています。',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              const SizedBox(height: 8),
              const Text(
                '高音質再生の署名解読には yt-dlp/ejs の EJS ソルバー（Unlicense）を使用します。同梱ライブラリは meriyah（ISC License）および astring（MIT License）です。',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _openUnisonWebsite,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Unison を開く'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// バージョン表示行。取得できない場合は何も出さない。
class _VersionLine extends ConsumerWidget {
  const _VersionLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(packageInfoProvider).value;
    if (info == null) return const SizedBox.shrink();
    return Text(
      'Kotone バージョン ${info.version} (beta)',
      style: const TextStyle(fontSize: 12.5, color: Colors.white70),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF14141B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w800, color: Colors.white),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _UnisonIdentityImportDialog extends StatefulWidget {
  const _UnisonIdentityImportDialog();

  @override
  State<_UnisonIdentityImportDialog> createState() =>
      _UnisonIdentityImportDialogState();
}

class _UnisonIdentityImportDialogState
    extends State<_UnisonIdentityImportDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      backgroundColor: const Color(0xFF17171F),
      title: const Text('BetterLyrics / Unison ID インポート'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'BetterLyrics 拡張機能または別端末からエクスポートした Identity JSON（version: 1）を貼り付けてください。現在の端末 ID は上書きされます。',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('settings_unison_import_field'),
              controller: _controller,
              maxLines: 6,
              decoration: const InputDecoration(
                hintText: '{"version": 1, "keyId": "...", ...}',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          key: const Key('settings_unison_import_confirm_btn'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('インポート'),
        ),
      ],
    );
  }
}
