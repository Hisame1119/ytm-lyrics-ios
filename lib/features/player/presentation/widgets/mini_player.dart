import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../ytm/presentation/widgets/ytm_artwork.dart';
import '../providers/player_providers.dart';

/// ボトムナビゲーションバー上部に常駐するミニプレイヤー。
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack),
    );
    if (track == null) {
      return const SizedBox.shrink();
    }

    final isPlaying = ref.watch(
      playerControllerProvider.select((s) => s.isPlaying),
    );
    final isLoading = ref.watch(
      playerControllerProvider.select((s) => s.isLoadingStream),
    );
    final durationMs = ref.watch(
      playerControllerProvider.select((s) => s.durationMs),
    );
    final positionNotifier = ref.watch(playerPositionNotifierProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push('/player'),
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        if (vx < -240) {
          unawaited(controller.skipToNext());
        } else if (vx > 240) {
          unawaited(controller.skipToPrevious());
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF191922),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<int>(
              valueListenable: positionNotifier,
              builder: (context, posMs, _) {
                final progress = durationMs > 0
                    ? (posMs / durationMs).clamp(0.0, 1.0)
                    : 0.0;
                return LinearProgressIndicator(
                  value: isLoading ? null : progress,
                  minHeight: 2.5,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFFFF0033),
                  ),
                );
              },
            ),
            SizedBox(
              height: 62,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    YtmArtwork(
                      artworkUrl: track.artworkUrl,
                      size: 44,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artist.isEmpty
                                ? 'YouTube Music'
                                : track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.66),
                                ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: isPlaying ? '一時停止' : '再生',
                      onPressed: () => unawaited(controller.togglePlayPause()),
                      icon: isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 28,
                              color: Colors.white,
                            ),
                    ),
                    IconButton(
                      tooltip: '次の曲',
                      onPressed: () => unawaited(controller.skipToNext()),
                      icon: const Icon(
                        Icons.skip_next_rounded,
                        size: 26,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
