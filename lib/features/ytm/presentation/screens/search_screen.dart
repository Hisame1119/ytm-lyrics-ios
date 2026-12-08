import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../player/presentation/providers/player_overlay_provider.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import '../widgets/account_settings_button.dart';
import '../widgets/ytm_shelf_section.dart';
import '../widgets/ytm_track_tile.dart';

/// 検索タブ画面（検索欄直結・アイコンフィルタ・履歴・未入力時のおすすめ発見棚）。
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  YtmSearchFilter _filter = YtmSearchFilter.songs;
  List<YtmTrack> _results = const [];
  bool _hasSearched = false;
  bool _isSearching = false;
  String? _errorMessage;
  int _searchGeneration = 0;

  @override
  void dispose() {
    _queryController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _executeSearch(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) {
      setState(() {
        _hasSearched = false;
        _isSearching = false;
        _results = const [];
        _errorMessage = null;
      });
      return;
    }

    final gen = ++_searchGeneration;
    setState(() {
      _hasSearched = true;
      _isSearching = true;
      _errorMessage = null;
    });

    unawaited(
      ref.read(playerControllerProvider.notifier).addSearchQuery(query),
    );

    try {
      final items = await ref
          .read(ytmInnerTubeClientProvider)
          .search(query, filter: _filter);
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _results = items;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _isSearching = false;
        _errorMessage = '検索に失敗しました: $e';
      });
    }
  }

  IconData _filterIcon(YtmSearchFilter f) {
    return switch (f) {
      YtmSearchFilter.all => Icons.grid_view_rounded,
      YtmSearchFilter.songs => Icons.music_note_rounded,
      YtmSearchFilter.videos => Icons.smart_display_outlined,
      YtmSearchFilter.albums => Icons.album_outlined,
      YtmSearchFilter.playlists => Icons.playlist_play_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(searchTabFocusTriggerProvider, (prev, next) {
      if (prev == next) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searchFocusNode.canRequestFocus) {
          _searchFocusNode.requestFocus();
        }
      });
    });

    final searchHistory = ref.watch(
      playerControllerProvider.select((s) => s.searchHistory),
    );
    final exploreAsync = ref.watch(ytmExploreShelvesProvider);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Container(
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A22),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(
                Icons.search_rounded,
                size: 20,
                color: Colors.white.withValues(alpha: 0.65),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _queryController,
                  focusNode: _searchFocusNode,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(color: Colors.white, fontSize: 14.5),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    hintText: '曲、アーティスト、アルバムを検索',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.48),
                      fontSize: 14,
                    ),
                    border: InputBorder.none,
                  ),
                  onChanged: (val) {
                    setState(() {
                      if (val.trim().isEmpty && _hasSearched) {
                        _hasSearched = false;
                        _results = const [];
                        _errorMessage = null;
                      }
                    });
                  },
                  onSubmitted: (value) => unawaited(_executeSearch(value)),
                ),
              ),
              if (_queryController.text.isNotEmpty)
                IconButton(
                  tooltip: 'クリア',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  onPressed: () {
                    _queryController.clear();
                    setState(() {
                      _hasSearched = false;
                      _results = const [];
                      _errorMessage = null;
                    });
                  },
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              IconButton(
                tooltip: '検索実行',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: () =>
                    unawaited(_executeSearch(_queryController.text)),
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              ),
            ],
          ),
        ),
        actions: const [AccountSettingsButton()],
      ),
      body: Column(
        children: [
          _buildFilterBar(),
          const Divider(height: 1),
          Expanded(
            child: SmoothContentSwitcher(
              alignment: Alignment.topCenter,
              child: _hasSearched
                  ? _buildSearchResultsBody()
                  : _buildDiscoveryAndHistoryBody(searchHistory, exploreAsync),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return SizedBox(
      height: 50,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        scrollDirection: Axis.horizontal,
        itemCount: YtmSearchFilter.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final f = YtmSearchFilter.values[index];
          final selected = f == _filter;
          return Semantics(
            label: f.label,
            button: true,
            selected: selected,
            child: Tooltip(
              message: f.label,
              child: Material(
                color: selected
                    ? const Color(0xFFFF0033).withValues(alpha: 0.24)
                    : Colors.white.withValues(alpha: 0.08),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(
                    color: selected
                        ? const Color(0xFFFF4D6D).withValues(alpha: 0.6)
                        : Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    if (_filter == f) return;
                    setState(() => _filter = f);
                    if (_queryController.text.trim().isNotEmpty) {
                      unawaited(_executeSearch(_queryController.text));
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Icon(
                      _filterIcon(f),
                      size: 18,
                      color: selected ? Colors.white : Colors.white70,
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

  Widget _buildDiscoveryAndHistoryBody(
    List<String> history,
    AsyncValue<List<YtmShelf>> exploreAsync,
  ) {
    return RefreshIndicator(
      key: ValueKey<String>('search_idle_${history.length}'),
      onRefresh: () async {
        ref.invalidate(ytmExploreShelvesProvider);
        await ref.read(ytmExploreShelvesProvider.future).catchError((_) {
          return const <YtmShelf>[];
        });
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (history.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 2),
              child: Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    size: 18,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '最近の検索',
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'すべて削除',
                    onPressed: () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .clearSearchHistory(),
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 20),
                  ),
                ],
              ),
            ),
            for (final term in history)
              ListTile(
                dense: true,
                leading: const Icon(Icons.history_rounded, size: 20),
                title: Text(term),
                trailing: IconButton(
                  tooltip: '履歴から削除',
                  onPressed: () => unawaited(
                    ref
                        .read(playerControllerProvider.notifier)
                        .removeSearchQuery(term),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
                onTap: () {
                  _queryController.text = term;
                  unawaited(_executeSearch(term));
                },
              ),
            const Divider(height: 16, color: Colors.white12),
          ],
          exploreAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(
                    Icons.explore_off_rounded,
                    size: 40,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'おすすめ発見棚を読み込めませんでした',
                    style: Theme.of(context).textTheme.titleSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  IconButton.filledTonal(
                    tooltip: '再読み込み',
                    onPressed: () => ref.invalidate(ytmExploreShelvesProvider),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            data: (shelves) => Column(
              children: [
                for (var i = 0; i < shelves.length; i++)
                  StaggeredFadeSlide(
                    index: i.clamp(0, 6),
                    child: YtmShelfSection(shelf: shelves[i]),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResultsBody() {
    if (_isSearching) {
      return const Center(
        key: ValueKey('search_loading'),
        child: CircularProgressIndicator(),
      );
    }
    if (_errorMessage != null) {
      return Center(
        key: const ValueKey('search_error'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_errorMessage!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              IconButton.filledTonal(
                tooltip: '再試行',
                onPressed: () =>
                    unawaited(_executeSearch(_queryController.text)),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
      );
    }
    if (_results.isEmpty) {
      return const Center(
        key: ValueKey('search_empty'),
        child: Text('検索結果が見つかりませんでした'),
      );
    }

    final playableResults = [
      for (final r in _results)
        if (r.isPlayable) r,
    ];
    return ListView.builder(
      key: ValueKey<String>(
        'search_results_${_filter.name}_${_results.length}',
      ),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _results.length,
      itemBuilder: (context, index) {
        return StaggeredFadeSlide(
          index: index.clamp(0, 6),
          beginOffset: const Offset(0, 0.04),
          child: YtmTrackTile(
            track: _results[index],
            queueContext: playableResults,
          ),
        );
      },
    );
  }
}
