import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../auth/domain/auth_models.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../lyrics/presentation/audio/local_demo_loader.dart';
import '../../../player/presentation/providers/player_overlay_provider.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import '../widgets/account_settings_button.dart';
import '../widgets/ytm_artwork.dart';
import '../widgets/ytm_browse_sheet.dart';
import '../widgets/ytm_shelf_section.dart';
import '../widgets/ytm_track_tile.dart';

enum _LibraryFilter {
  all(label: 'すべて', keyName: 'all'),
  playlists(label: 'プレイリスト', keyName: 'playlists'),
  liked(label: 'いいね', keyName: 'liked'),
  recent(label: '履歴', keyName: 'recent');

  const _LibraryFilter({required this.label, required this.keyName});

  final String label;
  final String keyName;
}

/// いいね済み楽曲・再生履歴・検証用プレイグラウンド導線を提供するライブラリ画面。
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  _LibraryFilter _filter = _LibraryFilter.all;
  bool _isGridView = false;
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
        ref.read(playerOverlayControllerProvider).expand(showLyrics: false);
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

  void _playSongs(List<YtmTrack> songs, {bool shuffle = false}) {
    final playable = [
      for (final s in songs)
        if (s.isPlayable) s,
    ];
    if (playable.isEmpty) return;
    final queue = shuffle ? ([...playable]..shuffle()) : playable;
    unawaited(ref.read(playerControllerProvider.notifier).playQueue(queue));
    ref.read(playerOverlayControllerProvider).expand(showLyrics: false);
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final authState = ref.watch(authControllerProvider);
    final accountLibraryAsync = ref.watch(ytmAccountLibraryProvider);
    final accountLikedAsync = ref.watch(ytmAccountLikedSongsProvider);
    final hasTrack = playerState.currentTrack != null;
    final bottomInset =
        PlayerArtworkLayout.floatingBottomInset(
          isMainTabRoute: true,
          hasTrack: hasTrack,
        ) +
        MediaQuery.paddingOf(context).bottom;

    final likedTracks = _resolveLikedTracks(
      likedIds: playerState.likedVideoIds,
      recentTracks: playerState.recentTracks,
      queueTracks: playerState.queue,
    );

    final showPlaylists =
        _filter == _LibraryFilter.all || _filter == _LibraryFilter.playlists;
    final showLiked =
        _filter == _LibraryFilter.all || _filter == _LibraryFilter.liked;
    final showRecent =
        _filter == _LibraryFilter.all || _filter == _LibraryFilter.recent;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: const Text(
          'ライブラリ',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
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
          padding: EdgeInsets.only(bottom: bottomInset),
          children: [
            _buildAccountBanner(context, authState.credentials),
            _buildFilterAndViewToolbar(),
            SmoothContentSwitcher(
              duration: AppMotion.fast,
              alignment: Alignment.topCenter,
              child: Column(
                key: ValueKey<String>('${_filter.name}_$_isGridView'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (authState.isSignedIn && showPlaylists)
                    SmoothContentSwitcher(
                      alignment: Alignment.topCenter,
                      child: accountLibraryAsync.when(
                        loading: () => const Padding(
                          key: ValueKey('library_account_loading'),
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (_, _) => const SizedBox.shrink(
                          key: ValueKey('library_account_error'),
                        ),
                        data: (shelves) => Column(
                          key: ValueKey<String>(
                            'library_account_data_${shelves.length}_$_isGridView',
                          ),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final shelf in shelves)
                              _isGridView
                                  ? _buildGridSection(
                                      context,
                                      title: shelf.title,
                                      tracks: shelf.items,
                                      browseId: shelf.browseId,
                                      browseParams: shelf.browseParams,
                                    )
                                  : YtmShelfSection(shelf: shelf),
                          ],
                        ),
                      ),
                    ),
                  if (authState.isSignedIn && showLiked)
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
                            ),
                            _buildPlayShufflePills(songs),
                            if (_isGridView)
                              _LibraryArtworkGrid(
                                tracks: songs.take(20).toList(growable: false),
                                queueContext: songs,
                              )
                            else
                              for (final song in songs.take(20))
                                YtmTrackTile(track: song, queueContext: songs),
                          ],
                        );
                      },
                    ),
                  if (showPlaylists) _buildToolsCard(context),
                  if (showLiked) ...[
                    _buildSectionHeader(context, title: 'いいねした曲'),
                    if (likedTracks.isEmpty)
                      _buildEmptyNotice(context, '再生画面のハートボタンから楽曲をいいねに追加できます')
                    else ...[
                      _buildPlayShufflePills(likedTracks),
                      if (_isGridView)
                        _LibraryArtworkGrid(
                          tracks: likedTracks,
                          queueContext: likedTracks,
                        )
                      else
                        for (final track in likedTracks)
                          YtmTrackTile(track: track, queueContext: likedTracks),
                    ],
                  ],
                  if (showRecent) ...[
                    _buildSectionHeader(context, title: '最近再生した曲'),
                    if (playerState.recentTracks.isEmpty)
                      _buildEmptyNotice(
                        context,
                        'まだ再生履歴がありません。曲を再生するとここに記録されます',
                      )
                    else if (_isGridView)
                      _LibraryArtworkGrid(
                        tracks: playerState.recentTracks,
                        queueContext: playerState.recentTracks,
                      )
                    else
                      for (final track in playerState.recentTracks)
                        YtmTrackTile(
                          track: track,
                          queueContext: playerState.recentTracks,
                        ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterAndViewToolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 4),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in _LibraryFilter.values) ...[
                    TactileScaleTap(
                      pressedScale: 0.94,
                      child: AnimatedContainer(
                        duration: AppMotion.fast,
                        curve: AppMotion.standard,
                        decoration: BoxDecoration(
                          color: _filter == f
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _filter == f
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: Key('library_filter_${f.keyName}'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => setState(() => _filter = f),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              child: AnimatedDefaultTextStyle(
                                duration: AppMotion.fast,
                                curve: AppMotion.standard,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _filter == f
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: _filter == f
                                      ? Colors.black
                                      : Colors.white.withValues(alpha: 0.90),
                                ),
                                child: Text(f.label),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            key: const Key('library_view_mode_toggle'),
            tooltip: _isGridView ? 'リスト表示に切替' : 'グリッド表示に切替',
            onPressed: () => setState(() => _isGridView = !_isGridView),
            icon: AnimatedSwitcher(
              duration: AppMotion.fast,
              switchInCurve: AppMotion.standard,
              switchOutCurve: const Threshold(1.0),
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.78,
                      end: 1.0,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: Icon(
                _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
                key: ValueKey<bool>(_isGridView),
                color: Colors.white.withValues(alpha: 0.88),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayShufflePills(List<YtmTrack> tracks) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: 'すべて再生',
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: () => _playSongs(tracks),
                icon: const Icon(
                  Icons.play_arrow_rounded,
                  size: 20,
                  color: Color(0xFFFF2D55),
                ),
                label: const Text(
                  '再生',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Tooltip(
              message: 'シャッフル再生',
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: () => _playSongs(tracks, shuffle: true),
                icon: const Icon(
                  Icons.shuffle_rounded,
                  size: 18,
                  color: Color(0xFFFF2D55),
                ),
                label: const Text(
                  'シャッフル',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGridSection(
    BuildContext context, {
    required String title,
    required List<YtmTrack> tracks,
    String? browseId,
    String? browseParams,
  }) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    final playable = [
      for (final t in tracks)
        if (t.isPlayable) t,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          context,
          title: title,
          trailing: (browseId != null && browseId.isNotEmpty)
              ? IconButton(
                  tooltip: 'すべて表示',
                  onPressed: () => unawaited(
                    showYtmBrowseSheet(
                      context,
                      title: title,
                      browseId: browseId,
                      browseParams: browseParams,
                    ),
                  ),
                  icon: const Icon(Icons.chevron_right_rounded),
                )
              : null,
        ),
        _LibraryArtworkGrid(tracks: tracks, queueContext: playable),
      ],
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
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF2D55),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _loadingLocalDemo ? null : _launchLocalDemo,
                  icon: _loadingLocalDemo
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.audiotrack_rounded, size: 18),
                  label: const Text('ローカルデモをプレイヤーで再生'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.09),
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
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

class _LibraryArtworkGrid extends StatelessWidget {
  const _LibraryArtworkGrid({required this.tracks, required this.queueContext});

  final List<YtmTrack> tracks;
  final List<YtmTrack> queueContext;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      key: const Key('library_grid_view'),
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 640 ? 4 : 2;
        const spacing = 12.0;
        final tileWidth =
            (constraints.maxWidth - 32 - spacing * (crossAxisCount - 1)) /
            crossAxisCount;
        final tileHeight = math.max(120.0, tileWidth + 54.0);
        final rows = (tracks.length + crossAxisCount - 1) ~/ crossAxisCount;
        final totalHeight = rows * tileHeight + (rows - 1) * spacing + 12.0;

        return SizedBox(
          height: totalHeight,
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
              childAspectRatio: tileWidth / tileHeight,
            ),
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              return _LibraryGridCard(
                track: tracks[index],
                queueContext: queueContext,
                artworkSize: math.max(80.0, tileWidth),
              );
            },
          ),
        );
      },
    );
  }
}

class _LibraryGridCard extends ConsumerStatefulWidget {
  const _LibraryGridCard({
    required this.track,
    required this.queueContext,
    required this.artworkSize,
  });

  final YtmTrack track;
  final List<YtmTrack> queueContext;
  final double artworkSize;

  @override
  ConsumerState<_LibraryGridCard> createState() => _LibraryGridCardState();
}

class _LibraryGridCardState extends ConsumerState<_LibraryGridCard> {
  final Object _heroTag = Object();
  final GlobalKey _artworkKey = GlobalKey();

  Rect? _measureRect() {
    final box = _artworkKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final currentVideoId = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack?.videoId),
    );
    final isCurrent = track.isPlayable && currentVideoId == track.videoId;
    final subtitle = track.artist.isNotEmpty
        ? track.artist
        : (track.subtitle?.trim() ?? '');

    final artwork = YtmArtwork(
      artworkUrl: track.artworkUrl,
      size: widget.artworkSize,
      borderRadius: BorderRadius.circular(12),
      fallbackIcon: track.isCollection
          ? Icons.album_rounded
          : Icons.music_note_rounded,
    );

    return TactileScaleTap(
      pressedScale: 0.96,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (track.isCollection && track.browseId != null) {
            unawaited(
              showYtmBrowseSheet(
                context,
                title: track.title,
                browseId: track.browseId!,
                artworkUrl: track.artworkUrl,
                subtitle: subtitle,
                heroTag: _heroTag,
              ),
            );
            return;
          }
          if (track.isPlayable) {
            final rect = _measureRect();
            unawaited(
              ref
                  .read(playerControllerProvider.notifier)
                  .playTrack(track, queue: widget.queueContext),
            );
            ref
                .read(playerOverlayControllerProvider)
                .expand(
                  fromArtworkRect: rect,
                  fromRadius: 12.0,
                  showLyrics: false,
                );
          }
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                KeyedSubtree(
                  key: _artworkKey,
                  child: track.isCollection
                      ? Hero(tag: _heroTag, child: artwork)
                      : artwork,
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: isCurrent ? 1.0 : 0.0,
                      duration: AppMotion.fast,
                      curve: AppMotion.standard,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            color: Color(0xFFFF2D55),
                            size: 30,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                color: isCurrent ? const Color(0xFFFF4D6D) : Colors.white,
              ),
            ),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: Colors.white.withValues(alpha: 0.62),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
