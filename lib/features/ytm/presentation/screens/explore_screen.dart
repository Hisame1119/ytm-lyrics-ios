import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import '../widgets/account_settings_button.dart';
import '../widgets/ytm_shelf_section.dart';

/// YouTube Music 探索画面（新着リリース・チャート・ムード＆ジャンル）。
class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shelvesAsync = ref.watch(ytmExploreShelvesProvider);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: const Text('探索', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: '検索',
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: '更新',
            onPressed: () => ref.invalidate(ytmExploreShelvesProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const AccountSettingsButton(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(ytmExploreShelvesProvider);
          await ref.read(ytmExploreShelvesProvider.future).catchError((_) {
            return const <YtmShelf>[];
          });
        },
        child: SmoothContentSwitcher(
          alignment: Alignment.topCenter,
          child: shelvesAsync.when(
            loading: () => const Center(
              key: ValueKey('explore_loading'),
              child: CircularProgressIndicator(),
            ),
            error: (err, _) => ListView(
              key: const ValueKey('explore_error'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 60),
                Icon(
                  Icons.explore_off_rounded,
                  size: 44,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 12),
                Text(
                  '探索フィードを読み込めませんでした',
                  style: Theme.of(context).textTheme.titleSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  '$err',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Colors.white.withValues(alpha: 0.56)),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.icon(
                    onPressed: () => ref.invalidate(ytmExploreShelvesProvider),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('再読み込み'),
                  ),
                ),
              ],
            ),
            data: (shelves) {
              if (shelves.isEmpty) {
                return ListView(
                  key: const ValueKey('explore_empty'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 120),
                    Center(child: Text('探索できるコンテンツがありません')),
                  ],
                );
              }
              return ListView.builder(
                key: ValueKey<int>(shelves.length),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: shelves.length,
                itemBuilder: (context, index) {
                  return StaggeredFadeSlide(
                    index: index,
                    child: YtmShelfSection(shelf: shelves[index]),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
