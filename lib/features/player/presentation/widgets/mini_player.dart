import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../ytm/presentation/widgets/ytm_artwork.dart';
import '../providers/player_providers.dart';

/// ボトムナビゲーションバー上部に常駐するミニプレイヤー。
class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({super.key});

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  double _dragOffsetX = 0.0;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack),
    );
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

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) {
        return SizeTransition(
          sizeFactor: animation,
          alignment: Alignment.topCenter,
          child: FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.35),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
        );
      },
      child: track == null
          ? const SizedBox.shrink(key: ValueKey('mini_player_empty'))
          : GestureDetector(
              key: const ValueKey('mini_player_active'),
              behavior: HitTestBehavior.opaque,
              onTap: () => context.push('/player'),
              onHorizontalDragStart: (_) {
                setState(() => _isDragging = true);
              },
              onHorizontalDragUpdate: (details) {
                setState(() {
                  _dragOffsetX = (_dragOffsetX + details.delta.dx).clamp(
                    -48.0,
                    48.0,
                  );
                });
              },
              onHorizontalDragCancel: () {
                setState(() {
                  _isDragging = false;
                  _dragOffsetX = 0.0;
                });
              },
              onHorizontalDragEnd: (details) {
                final vx = details.primaryVelocity ?? 0;
                final dx = _dragOffsetX;
                setState(() {
                  _isDragging = false;
                  _dragOffsetX = 0.0;
                });
                if (vx < -240 || dx <= -36) {
                  unawaited(controller.skipToNext());
                } else if (vx > 240 || dx >= 36) {
                  unawaited(controller.skipToPrevious());
                }
              },
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: _dragOffsetX),
                duration: _isDragging
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: AppMotion.standard,
                builder: (context, dx, child) {
                  return Transform.translate(
                    offset: Offset(dx, 0),
                    child: child,
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF191922),
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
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
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.12,
                            ),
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
                              Expanded(
                                child: SmoothContentSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  beginOffset: const Offset(0.05, 0),
                                  alignment: Alignment.centerLeft,
                                  child: Row(
                                    key: ValueKey<String>(
                                      '${track.videoId}:${track.title}',
                                    ),
                                    children: [
                                      YtmArtwork(
                                        artworkUrl: track.artworkUrl,
                                        size: 44,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyMedium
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
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.66,
                                                        ),
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              TactileScaleTap(
                                pressedScale: 0.90,
                                child: IconButton(
                                  tooltip: isPlaying ? '一時停止' : '再生',
                                  onPressed: () =>
                                      unawaited(controller.togglePlayPause()),
                                  icon: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 160),
                                    switchInCurve: AppMotion.standard,
                                    transitionBuilder: (child, animation) {
                                      return FadeTransition(
                                        opacity: animation,
                                        child: ScaleTransition(
                                          scale: Tween<double>(
                                            begin: 0.8,
                                            end: 1.0,
                                          ).animate(animation),
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: isLoading
                                        ? const SizedBox(
                                            key: ValueKey('mini_loading'),
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Icon(
                                            isPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            key: ValueKey<bool>(isPlaying),
                                            size: 28,
                                            color: Colors.white,
                                          ),
                                  ),
                                ),
                              ),
                              TactileScaleTap(
                                pressedScale: 0.90,
                                child: IconButton(
                                  tooltip: '次の曲',
                                  onPressed: () =>
                                      unawaited(controller.skipToNext()),
                                  icon: const Icon(
                                    Icons.skip_next_rounded,
                                    size: 26,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
