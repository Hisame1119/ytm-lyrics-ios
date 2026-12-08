import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../auth/domain/auth_models.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../lyrics/presentation/audio/local_demo_loader.dart';
import '../../../player/presentation/providers/player_overlay_provider.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import '../widgets/account_settings_button.dart';
import '../widgets/ytm_artwork.dart';
import '../widgets/ytm_shelf_section.dart';
import '../widgets/ytm_track_tile.dart';

/// いいね済み楽曲・再生履歴・検証用プレイグラウンド導線を提供するライブラリ画面。
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  bool _loadingLocalDemo = false;

  Future<void> _launchLocalDemo() async {
    if (_loadingLocalDemo) return;
    setState(() => _loadingLocalDemo = true);
    try {
      final demo = await loadBundledLocalDemo();
      if (!mounted) return;
      if (demo == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('バンドル済みローカルデモ（web/local_demo/）は現在利用できません'),
          ),
        );
        return;
      }
      await ref.read(playerControllerProvider.notifier).playLocalDemo(demo);
      if (mounted) {
        ref.read(playerOverlayControllerProvider).expand();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('ローカルデモ読み込みエラー: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _loadingLocalDemo = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final authState = ref.watch(authControllerProvider);
    final accountLibraryAsync = ref.watch(ytmAccountLibraryProvider);
    final accountLikedAsync = ref.watch(ytmAccountLikedSongsProvider);

    final likedTracks = _resolveLikedTracks(
      likedIds: playerState.likedVideoIds,
      recentTracks: playerState.recentTracks,
      queueTracks: playerState.queue,
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: const Text(
          'ライブラリ',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: const [AccountSettingsButton()],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          if (authState.isSignedIn) {
            ref.invalidate(ytmAccountLibraryProvider);
            ref.invalidate(ytmAccountLikedSongsProvider);
            await Future.wait([
              ref
                  .read(ytmAccountLibraryProvider.future)
                  .catchError((_) => const <YtmShelf>[]),
              ref
                  .read(ytmAccountLikedSongsProvider.future)
                  .catchError((_) => const <YtmTrack>[]),
            ]);
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _buildAccountBanner(context, authState.credentials),
            if (authState.isSignedIn) ...[
              accountLibraryAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => const SizedBox.shrink(),
                data: (shelves) => Column(
                  children: [
                    for (final shelf in shelves) YtmShelfSection(shelf: shelf),
                  ],
                ),
              ),
              accountLikedAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (songs) {
                  if (songs.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSectionHeader(
                        context,
                        title: 'YouTube Music の高評価した曲',
                        trailing: IconButton(
                          tooltip: 'すべて再生',
                          onPressed: () => unawaited(
                            ref
                                .read(playerControllerProvider.notifier)
                                .playQueue(songs),
                          ),
                          icon: const Icon(
                            Icons.play_circle_filled_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      for (final song in songs.take(20))
                        YtmTrackTile(track: song, queueContext: songs),
                    ],
                  );
                },
              ),
            ],
            _buildToolsCard(context),
            _buildSectionHeader(
              context,
              title: 'いいねした曲',
              trailing: likedTracks.isNotEmpty
                  ? IconButton(
                      tooltip: 'すべて再生',
                      onPressed: () {
                        unawaited(
                          ref
                              .read(playerControllerProvider.notifier)
                              .playQueue(likedTracks),
                        );
                      },
                      icon: const Icon(
                        Icons.play_circle_filled_rounded,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
            if (likedTracks.isEmpty)
              _buildEmptyNotice(context, '再生画面のハートボタンから楽曲をいいねに追加できます')
            else
              for (final track in likedTracks)
                YtmTrackTile(track: track, queueContext: likedTracks),
            _buildSectionHeader(context, title: '最近再生した曲'),
            if (playerState.recentTracks.isEmpty)
              _buildEmptyNotice(context, 'まだ再生履歴がありません。曲を再生するとここに記録されます')
            else
              for (final track in playerState.recentTracks)
                YtmTrackTile(
                  track: track,
                  queueContext: playerState.recentTracks,
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountBanner(
    BuildContext context,
    YtmAuthCredentials? credentials,
  ) {
    final isSignedIn = credentials != null && credentials.isValid;
    final name = isSignedIn
        ? ((credentials.accountName?.isNotEmpty == true)
              ? credentials.accountName!
              : 'YouTube Music アカウント連携済み')
        : 'ゲストモード';
    final handle = isSignedIn
        ? (credentials.accountHandle ?? 'ライブラリ・高評価を同期中')
        : 'Google でログインしてライブラリや高評価を同期できます';
    final avatarUrl = isSignedIn ? credentials.avatarUrl : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
      child: InkWell(
        onTap: () => context.push(isSignedIn ? '/settings' : '/auth/login'),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSignedIn
                  ? const Color(0xFF4ADE80).withValues(alpha: 0.35)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Row(
            children: [
              YtmArtwork(
                artworkUrl: avatarUrl,
                size: 42,
                borderRadius: BorderRadius.circular(999),
                fallbackIcon: isSignedIn
                    ? Icons.verified_user_rounded
                    : Icons.account_circle_outlined,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.66),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isSignedIn ? Icons.tune_rounded : Icons.login_rounded,
                color: Colors.white.withValues(alpha: 0.78),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolsCard(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Container(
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
              'ローカル検証・歌詞ツール',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: Colors.white),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _loadingLocalDemo ? null : _launchLocalDemo,
                  icon: _loadingLocalDemo
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.audiotrack_rounded, size: 18),
                  label: const Text('ローカルデモをプレイヤーで再生'),
                ),
                OutlinedButton.icon(
                  onPressed: () => context.push('/playground'),
                  icon: const Icon(Icons.lyrics_outlined, size: 18),
                  label: const Text('歌詞プレイグラウンド'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required String title,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _buildEmptyNotice(BuildContext context, String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Colors.white.withValues(alpha: 0.58)),
      ),
    );
  }

  List<YtmTrack> _resolveLikedTracks({
    required Set<String> likedIds,
    required List<YtmTrack> recentTracks,
    required List<YtmTrack> queueTracks,
  }) {
    if (likedIds.isEmpty) return const [];
    final byId = <String, YtmTrack>{};
    for (final t in [...recentTracks, ...queueTracks]) {
      if (likedIds.contains(t.videoId)) {
        byId.putIfAbsent(t.videoId, () => t);
      }
    }
    return byId.values.toList(growable: false);
  }
}
