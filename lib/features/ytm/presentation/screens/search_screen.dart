import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../../player/presentation/widgets/mini_player.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import '../widgets/ytm_track_tile.dart';

/// YouTube Music 検索画面（履歴・フィルタ切替対応）。
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _queryController = TextEditingController();
  YtmSearchFilter _filter = YtmSearchFilter.songs;
  List<YtmTrack> _results = const [];
  bool _hasSearched = false;
  bool _isSearching = false;
  String? _errorMessage;
  int _searchGeneration = 0;

  @override
  void dispose() {
    _queryController.dispose();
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

  @override
  Widget build(BuildContext context) {
    final searchHistory = ref.watch(
      playerControllerProvider.select((s) => s.searchHistory),
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: TextField(
          controller: _queryController,
          textInputAction: TextInputAction.search,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: '曲、アーティスト、アルバムを検索',
            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
            border: InputBorder.none,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (value) => unawaited(_executeSearch(value)),
        ),
        actions: [
          if (_queryController.text.isNotEmpty)
            IconButton(
              tooltip: 'クリア',
              onPressed: () {
                _queryController.clear();
                setState(() {
                  _hasSearched = false;
                  _results = const [];
                  _errorMessage = null;
                });
              },
              icon: const Icon(Icons.close_rounded),
            ),
          IconButton(
            tooltip: '検索実行',
            onPressed: () => unawaited(_executeSearch(_queryController.text)),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilterChips(),
          const Divider(height: 1),
          Expanded(
            child: SmoothContentSwitcher(
              alignment: Alignment.topCenter,
              child: _hasSearched
                  ? _buildSearchResultsBody()
                  : _buildHistoryBody(searchHistory),
            ),
          ),
          const SafeArea(top: false, child: MiniPlayer()),
        ],
      ),
    );
  }

  Widget _buildFilterChips() {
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
          return ChoiceChip(
            label: Text(f.label),
            selected: selected,
            onSelected: (_) {
              if (_filter == f) return;
              setState(() => _filter = f);
              if (_queryController.text.trim().isNotEmpty) {
                unawaited(_executeSearch(_queryController.text));
              }
            },
          );
        },
      ),
    );
  }

  Widget _buildHistoryBody(List<String> history) {
    if (history.isEmpty) {
      return Center(
        key: const ValueKey('search_history_empty'),
        child: Text(
          'キーワードを入力して YouTube Music を検索します',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Colors.white.withValues(alpha: 0.6)),
        ),
      );
    }

    return ListView(
      key: ValueKey<int>(history.length),
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '最近の検索',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () => unawaited(
                  ref
                      .read(playerControllerProvider.notifier)
                      .clearSearchHistory(),
                ),
                child: const Text('すべて削除'),
              ),
            ],
          ),
        ),
        for (final term in history)
          ListTile(
            leading: const Icon(Icons.history_rounded),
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
      ],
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
              FilledButton(
                onPressed: () =>
                    unawaited(_executeSearch(_queryController.text)),
                child: const Text('再試行'),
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
