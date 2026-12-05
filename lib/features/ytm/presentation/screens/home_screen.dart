import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import '../widgets/account_settings_button.dart';
import '../widgets/ytm_shelf_section.dart';

/// YouTube Music ホーム画面。
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shelvesAsync = ref.watch(ytmHomeShelvesProvider);
    final recentTracks = ref.watch(
      playerControllerProvider.select((s) => s.recentTracks),
    );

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
                color: Color(0xFFFF0033),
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
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '検索',
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: '更新',
            onPressed: () => ref.invalidate(ytmHomeShelvesProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const AccountSettingsButton(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(ytmHomeShelvesProvider);
          await ref.read(ytmHomeShelvesProvider.future).catchError((_) {
            return const <YtmShelf>[];
          });
        },
        child: SmoothContentSwitcher(
          alignment: Alignment.topCenter,
          child: shelvesAsync.when(
            loading: () => _buildLoadingBody(context, recentTracks),
            error: (err, _) => _buildErrorBody(context, ref, recentTracks, err),
            data: (shelves) =>
                _buildShelvesList(context, recentTracks, shelves),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingBody(BuildContext context, List<YtmTrack> recentTracks) {
    if (recentTracks.isNotEmpty) {
      return ListView(
        key: const ValueKey('home_loading_with_recent'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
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
    return const Center(
      key: ValueKey('home_loading'),
      child: CircularProgressIndicator(),
    );
  }

  Widget _buildErrorBody(
    BuildContext context,
    WidgetRef ref,
    List<YtmTrack> recentTracks,
    Object error,
  ) {
    return ListView(
      key: const ValueKey('home_error'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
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
              FilledButton.icon(
                onPressed: () => ref.invalidate(ytmHomeShelvesProvider),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('再読み込み'),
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
      return ListView(
        key: const ValueKey('home_empty'),
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 120),
          Center(child: Text('表示できるおすすめ項目がありません')),
        ],
      );
    }

    return ListView(
      key: ValueKey<int>(shelves.length + recentTracks.length),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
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
            child: YtmShelfSection(shelf: shelves[i]),
          ),
      ],
    );
  }
}
