import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_glass.dart';
import '../../../../app/ui_motion.dart';
import '../../../downloads/presentation/providers/download_providers.dart';
import '../../../lyrics/presentation/providers/lyrics_providers.dart';
import '../../../ytm/presentation/widgets/ytm_artwork.dart';
import '../providers/player_overlay_provider.dart';
import '../providers/player_providers.dart';

/// ボトムナビゲーションバー上部に浮遊するグラスピル型ミニプレイヤー。
class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({
    super.key,
    this.hideArtwork = false,
    this.enableBlur = true,
  });

  final bool hideArtwork;
  final bool enableBlur;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  double _dragOffsetX = 0.0;
  bool _isDraggingX = false;

  @override
  Widget build(BuildContext context) {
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
    final lowPowerMode = ref.watch(
      lyricsSettingsProvider.select((s) => s.lowPowerMode),
    );
    final offlineArtworkUrl = ref.watch(
      downloadControllerProvider.select(
        (s) => s.offlineArtworkUrlFor(track.videoId),
      ),
    );
    final effectiveArtworkUrl = offlineArtworkUrl ?? track.artworkUrl;
    final positionNotifier = ref.watch(playerPositionNotifierProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final overlay = ref.read(playerOverlayControllerProvider);

    return GestureDetector(
      key: const Key('mini_player_active'),
      behavior: HitTestBehavior.opaque,
      onTap: () => overlay.expand(),
      onVerticalDragUpdate: (details) {
        overlay.dragUpdate(details.delta.dy, MediaQuery.sizeOf(context).height);
      },
      onVerticalDragEnd: (details) {
        overlay.dragEnd(details.primaryVelocity ?? 0);
      },
      onHorizontalDragStart: (_) {
        setState(() => _isDraggingX = true);
      },
      onHorizontalDragUpdate: (details) {
        setState(() {
          _dragOffsetX = (_dragOffsetX + details.delta.dx).clamp(-48.0, 48.0);
        });
      },
      onHorizontalDragCancel: () {
        setState(() {
          _isDraggingX = false;
          _dragOffsetX = 0.0;
        });
      },
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        final dx = _dragOffsetX;
        setState(() {
          _isDraggingX = false;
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
        duration: _isDraggingX
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: AppMotion.standard,
        builder: (context, dx, child) {
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
        child: SizedBox(
          height: PlayerArtworkLayout.miniPlayerHeight,
          child: FrostedGlassSurface(
            borderRadius: BorderRadius.circular(999),
            lowPowerMode: lowPowerMode,
            enableBlur: widget.enableBlur,
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      PlayerArtworkLayout.miniArtworkLeftPadding,
                      0,
                      6,
                      0,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Opacity(
                          opacity: widget.hideArtwork ? 0.0 : 1.0,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            switchInCurve: AppMotion.standard,
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween<double>(
                                    begin: 0.92,
                                    end: 1.0,
                                  ).animate(animation),
                                  child: child,
                                ),
                              );
                            },
                            child: YtmArtwork(
                              key: ValueKey<String>(
                                'mini_art_${track.videoId}_${effectiveArtworkUrl ?? ''}',
                              ),
                              artworkUrl: effectiveArtworkUrl,
                              size: PlayerArtworkLayout.miniArtworkSize,
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SmoothContentSwitcher(
                            duration: const Duration(milliseconds: 220),
                            beginOffset: const Offset(0.05, 0),
                            alignment: Alignment.centerLeft,
                            child: Column(
                              key: ValueKey<String>(
                                '${track.videoId}:${track.title}',
                              ),
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    height: 1.2,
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
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.2,
                                    color: Colors.white.withValues(alpha: 0.66),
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
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 40,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: () =>
                                unawaited(controller.togglePlayPause()),
                            icon: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              switchInCurve: AppMotion.standard,
                              switchOutCurve: const Threshold(1.0),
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
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      key: ValueKey<bool>(isPlaying),
                                      size: 26,
                                      color: Colors.white,
                                    ),
                            ),
                          ),
                        ),
                        TactileScaleTap(
                          pressedScale: 0.90,
                          child: IconButton(
                            tooltip: '次の曲',
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 40,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: () => unawaited(controller.skipToNext()),
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              size: 24,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 2,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: ValueListenableBuilder<int>(
                      valueListenable: positionNotifier,
                      builder: (context, posMs, _) {
                        final progress = durationMs > 0
                            ? (posMs / durationMs).clamp(0.0, 1.0)
                            : 0.0;
                        return LinearProgressIndicator(
                          value: isLoading ? null : progress,
                          minHeight: 2.0,
                          backgroundColor: Colors.white.withValues(alpha: 0.12),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFFFF2D55),
                          ),
                        );
                      },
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
