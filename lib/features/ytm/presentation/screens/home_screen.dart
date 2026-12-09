import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../player/presentation/providers/player_overlay_provider.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import '../widgets/account_settings_button.dart';
import '../widgets/ytm_artwork.dart';
import '../widgets/ytm_browse_sheet.dart';
import '../widgets/ytm_shelf_section.dart';
import '../widgets/ytm_track_tile.dart';

/// YouTube Music × Apple Music 融合ホーム画面（ムードチップ＋3×3スピードダイヤル＋カルーセル棚）。
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const List<String> _moodOptions = [
    'すべて',
    'リラックス',
    'ワークアウト',
    '集中',
    'エナジー',
    '通勤・通学',
    '睡眠',
  ];

  String? _selectedMood;
  final Map<String, List<YtmTrack>> _moodCache = {};
  bool _isLoadingMood = false;
  String? _moodError;
  int _moodRequestGen = 0;

  Future<void> _selectMood(String mood, {bool forceRefresh = false}) async {
    if (mood == 'すべて' || (!forceRefresh && _selectedMood == mood)) {
      _moodRequestGen++;
      setState(() {
        _selectedMood = null;
        _isLoadingMood = false;
        _moodError = null;
      });
      return;
    }

    final gen = ++_moodRequestGen;
    final scope = ref.read(authControllerProvider).feedCacheScope;
    final cacheStore = ref.read(ytmFeedCacheStoreProvider);

    if (!forceRefresh) {
      final memoryCached = _moodCache[mood];
      if (memoryCached != null) {
        setState(() {
          _selectedMood = mood;
          _isLoadingMood = false;
          _moodError = null;
        });
        return;
      }

      final diskCached = await cacheStore.loadTracks(scope, 'mood_$mood');
      if (!mounted || gen != _moodRequestGen) return;
      if (diskCached != null && diskCached.isNotEmpty) {
        setState(() {
          _moodCache[mood] = diskCached;
          _selectedMood = mood;
          _isLoadingMood = false;
          _moodError = null;
        });
        unawaited(_refreshMoodSilently(mood, scope: scope, gen: gen));
        return;
      }
    }

    setState(() {
      _selectedMood = mood;
      _isLoadingMood = true;
      _moodError = null;
    });

    try {
      final results = await ref
          .read(ytmInnerTubeClientProvider)
          .search('$mood 音楽', filter: YtmSearchFilter.songs);
      if (!mounted || gen != _moodRequestGen) return;
      unawaited(cacheStore.saveTracks(scope, 'mood_$mood', results));
      setState(() {
        _moodCache[mood] = results;
        _isLoadingMood = false;
      });
    } catch (e) {
      if (!mounted || gen != _moodRequestGen) return;
      setState(() {
        _isLoadingMood = false;
        _moodError = 'ムード楽曲を読み込めませんでした: $e';
      });
    }
  }

  Future<void> _refreshMoodSilently(
    String mood, {
    required String scope,
    required int gen,
  }) async {
    try {
      final results = await ref
          .read(ytmInnerTubeClientProvider)
          .search('$mood 音楽', filter: YtmSearchFilter.songs);
      if (!mounted || gen != _moodRequestGen) return;
      unawaited(
        ref
            .read(ytmFeedCacheStoreProvider)
            .saveTracks(scope, 'mood_$mood', results),
      );
      setState(() {
        _moodCache[mood] = results;
      });
    } catch (_) {
      // キャッシュ済み表示を維持する
    }
  }

  @override
  Widget build(BuildContext context) {
    final shelvesAsync = ref.watch(ytmHomeShelvesProvider);
    final recentTracks = ref.watch(
      playerControllerProvider.select((s) => s.recentTracks),
    );
    final hasTrack = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack != null),
    );
    final bottomInset =
        PlayerArtworkLayout.floatingBottomInset(
          isMainTabRoute: true,
          hasTrack: hasTrack,
        ) +
        MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFFF2D55), Color(0xFFFF0033)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'YTM Music',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '更新',
            onPressed: () {
              final mood = _selectedMood;
              if (mood != null) {
                _moodCache.remove(mood);
                unawaited(_selectMood(mood, forceRefresh: true));
              } else {
                unawaited(ref.read(ytmHomeShelvesProvider.notifier).refresh());
              }
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
          const AccountSettingsButton(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final mood = _selectedMood;
          if (mood != null) {
            _moodCache.remove(mood);
            await _selectMood(mood, forceRefresh: true);
            return;
          }
          await ref.read(ytmHomeShelvesProvider.notifier).refresh();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottomInset),
          children: [
            _buildMoodChipBar(),
            SmoothContentSwitcher(
              alignment: Alignment.topCenter,
              child: _selectedMood != null
                  ? _buildMoodBody(context, _selectedMood!)
                  : shelvesAsync.when(
                      loading: () => _buildLoadingBody(context, recentTracks),
                      error: (err, _) =>
                          _buildErrorBody(context, ref, recentTracks, err),
                      data: (shelves) =>
                          _buildShelvesList(context, recentTracks, shelves),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMoodChipBar() {
    return SizedBox(
      height: 46,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        scrollDirection: Axis.horizontal,
        itemCount: _moodOptions.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final label = _moodOptions[index];
          final selected =
              (label == 'すべて' && _selectedMood == null) ||
              _selectedMood == label;
          return TactileScaleTap(
            pressedScale: 0.94,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.standard,
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.14),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: Key('home_mood_chip_$label'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => unawaited(_selectMood(label)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: AppMotion.fast,
                        curve: AppMotion.standard,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: selected
                              ? Colors.black
                              : Colors.white.withValues(alpha: 0.90),
                        ),
                        child: Text(label),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMoodBody(BuildContext context, String mood) {
    final tracks = _moodCache[mood] ?? const <YtmTrack>[];
    final playable = [
      for (final t in tracks)
        if (t.isPlayable) t,
    ];

    if (_isLoadingMood) {
      return Padding(
        key: ValueKey<String>('home_mood_${mood}_loading'),
        padding: const EdgeInsets.symmetric(vertical: 64),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_moodError != null) {
      return Padding(
        key: ValueKey<String>('home_mood_${mood}_error'),
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(_moodError!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            IconButton.filledTonal(
              tooltip: '再読み込み',
              onPressed: () {
                _moodCache.remove(mood);
                unawaited(_selectMood(mood, forceRefresh: true));
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
      );
    }
    if (tracks.isEmpty) {
      return Padding(
        key: ValueKey<String>('home_mood_${mood}_empty'),
        padding: const EdgeInsets.symmetric(vertical: 64),
        child: const Center(child: Text('該当する楽曲が見つかりませんでした')),
      );
    }

    final extraTracks = (playable.isNotEmpty ? tracks.skip(9) : tracks).toList(
      growable: false,
    );
    return Column(
      key: ValueKey<String>('home_mood_${mood}_data_${tracks.length}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (playable.isNotEmpty)
          StaggeredFadeSlide(
            index: 0,
            child: _HomeSpeedDialSection(
              shelf: YtmShelf(
                title: '$mood のスピードダイヤル',
                items: playable.take(9).toList(growable: false),
              ),
            ),
          ),
        if (tracks.length > 9 || playable.isEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text(
              'さらにチェック',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          for (var i = 0; i < extraTracks.length; i++)
            StaggeredFadeSlide(
              index: i.clamp(0, 6),
              beginOffset: const Offset(0, 0.04),
              child: YtmTrackTile(
                track: extraTracks[i],
                queueContext: playable,
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildLoadingBody(BuildContext context, List<YtmTrack> recentTracks) {
    return Column(
      key: const ValueKey('home_loading'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recentTracks.isNotEmpty)
          YtmShelfSection(
            shelf: YtmShelf(
              title: '最近再生した曲',
              items: recentTracks.take(10).toList(growable: false),
            ),
          ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
    );
  }

  Widget _buildErrorBody(
    BuildContext context,
    WidgetRef ref,
    List<YtmTrack> recentTracks,
    Object error,
  ) {
    return Column(
      key: const ValueKey('home_error'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recentTracks.isNotEmpty)
          YtmShelfSection(
            shelf: YtmShelf(
              title: '最近再生した曲',
              items: recentTracks.take(10).toList(growable: false),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 44,
                color: Colors.white.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              Text(
                'ホームフィードを読み込めませんでした',
                style: Theme.of(context).textTheme.titleSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '$error',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Colors.white.withValues(alpha: 0.56)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              IconButton.filledTonal(
                tooltip: '再読み込み',
                onPressed: () => unawaited(
                  ref.read(ytmHomeShelvesProvider.notifier).refresh(),
                ),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildShelvesList(
    BuildContext context,
    List<YtmTrack> recentTracks,
    List<YtmShelf> shelves,
  ) {
    if (shelves.isEmpty && recentTracks.isEmpty) {
      return const Padding(
        key: ValueKey('home_empty'),
        padding: EdgeInsets.only(top: 100),
        child: Center(child: Text('表示できるおすすめ項目がありません')),
      );
    }

    final speedDialIndex = shelves.indexWhere(
      (s) => s.items.any((t) => t.isPlayable),
    );

    return Column(
      key: ValueKey<String>(
        'home_data_${shelves.length}_${recentTracks.length}',
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recentTracks.isNotEmpty)
          StaggeredFadeSlide(
            index: 0,
            child: YtmShelfSection(
              shelf: YtmShelf(
                title: '最近再生した曲',
                items: recentTracks.take(10).toList(growable: false),
              ),
            ),
          ),
        for (var i = 0; i < shelves.length; i++)
          StaggeredFadeSlide(
            index: recentTracks.isNotEmpty ? i + 1 : i,
            child: i == speedDialIndex
                ? _HomeSpeedDialSection(shelf: shelves[i])
                : YtmShelfSection(shelf: shelves[i]),
          ),
      ],
    );
  }
}

/// YouTube Music 風の 3×3 スピードダイヤル（ページング＋ドット＋サムネイル飛行遷移対応）。
class _HomeSpeedDialSection extends StatefulWidget {
  const _HomeSpeedDialSection({required this.shelf});

  final YtmShelf shelf;

  @override
  State<_HomeSpeedDialSection> createState() => _HomeSpeedDialSectionState();
}

class _HomeSpeedDialSectionState extends State<_HomeSpeedDialSection> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.shelf.items;
    if (items.isEmpty) return const SizedBox.shrink();

    final playableItems = [
      for (final item in items)
        if (item.isPlayable) item,
    ];
    final pages = <List<YtmTrack>>[
      for (var i = 0; i < items.length; i += 9)
        items.sublist(i, math.min(i + 9, items.length)),
    ];
    final maxItemsInPage = pages.fold<int>(
      0,
      (prev, page) => math.max(prev, page.length),
    );
    final rows = ((maxItemsInPage + 2) ~/ 3).clamp(1, 3);

    return Column(
      key: const Key('home_speed_dial_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.shelf.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              if (widget.shelf.browseId != null &&
                  widget.shelf.browseId!.isNotEmpty)
                IconButton(
                  tooltip: 'すべて表示',
                  onPressed: () {
                    unawaited(
                      showYtmBrowseSheet(
                        context,
                        title: widget.shelf.title,
                        browseId: widget.shelf.browseId!,
                        browseParams: widget.shelf.browseParams,
                      ),
                    );
                  },
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            const horizontalPad = 16.0;
            const spacing = 10.0;
            final gridWidth = math.min(
              math.max(0.0, constraints.maxWidth - horizontalPad * 2),
              460.0,
            );
            final tileSide = math.max(64.0, (gridWidth - spacing * 2) / 3);
            final gridHeight = rows * tileSide + (rows - 1) * spacing;

            return Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: gridWidth + horizontalPad * 2,
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: gridHeight,
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: pages.length,
                        onPageChanged: (idx) =>
                            setState(() => _currentPage = idx),
                        itemBuilder: (context, pageIdx) {
                          final pageItems = pages[pageIdx];
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: horizontalPad,
                            ),
                            child: GridView.builder(
                              physics: const NeverScrollableScrollPhysics(),
                              padding: EdgeInsets.zero,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 3,
                                    crossAxisSpacing: spacing,
                                    mainAxisSpacing: spacing,
                                    childAspectRatio: 1.0,
                                  ),
                              itemCount: pageItems.length,
                              itemBuilder: (context, idx) {
                                return _SpeedDialTile(
                                  item: pageItems[idx],
                                  queueContext: playableItems,
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    if (pages.length > 1) ...[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < pages.length; i++)
                            AnimatedContainer(
                              duration: AppMotion.fast,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              width: i == _currentPage ? 16 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: i == _currentPage
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.28),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SpeedDialTile extends ConsumerStatefulWidget {
  const _SpeedDialTile({required this.item, required this.queueContext});

  final YtmTrack item;
  final List<YtmTrack> queueContext;

  @override
  ConsumerState<_SpeedDialTile> createState() => _SpeedDialTileState();
}

class _SpeedDialTileState extends ConsumerState<_SpeedDialTile> {
  final Object _heroTag = Object();
  final GlobalKey _artworkKey = GlobalKey();

  Rect? _measureRect() {
    final box = _artworkKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final currentVideoId = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack?.videoId),
    );
    final isCurrent = item.isPlayable && currentVideoId == item.videoId;

    return TactileScaleTap(
      pressedScale: 0.95,
      child: KeyedSubtree(
        key: _artworkKey,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Material(
            color: const Color(0xFF171720),
            child: InkWell(
              onTap: () {
                if (item.isCollection && item.browseId != null) {
                  unawaited(
                    showYtmBrowseSheet(
                      context,
                      title: item.title,
                      browseId: item.browseId!,
                      artworkUrl: item.artworkUrl,
                      subtitle: item.artist,
                      heroTag: _heroTag,
                    ),
                  );
                  return;
                }
                if (item.isPlayable) {
                  final rect = _measureRect();
                  unawaited(
                    ref
                        .read(playerControllerProvider.notifier)
                        .playTrack(item, queue: widget.queueContext),
                  );
                  ref
                      .read(playerOverlayControllerProvider)
                      .expand(
                        fromArtworkRect: rect,
                        fromRadius: 10.0,
                        showLyrics: false,
                      );
                }
              },
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final side = math.min(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  final art = YtmArtwork(
                    artworkUrl: item.artworkUrl,
                    size: side,
                    borderRadius: BorderRadius.circular(10),
                    fallbackIcon: item.isCollection
                        ? Icons.album_rounded
                        : Icons.music_note_rounded,
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      item.isCollection ? Hero(tag: _heroTag, child: art) : art,
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.38, 1.0],
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.84),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: isCurrent ? 1.0 : 0.0,
                            duration: AppMotion.fast,
                            curve: AppMotion.standard,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.42),
                              ),
                              child: const Center(
                                child: Icon(
                                  Icons.graphic_eq_rounded,
                                  color: Color(0xFFFF2D55),
                                  size: 28,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 7,
                        right: 7,
                        bottom: 6,
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isCurrent
                                ? const Color(0xFFFF8099)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
