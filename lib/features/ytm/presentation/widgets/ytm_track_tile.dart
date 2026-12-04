import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import 'ytm_artwork.dart';
import 'ytm_browse_sheet.dart';

enum _TrackMenuAction { playNext, addToQueue, toggleLike }

/// YouTube Music の楽曲・コレクション 1 行表示タイル。
class YtmTrackTile extends ConsumerWidget {
  const YtmTrackTile({
    super.key,
    required this.track,
    this.queueContext,
    this.onTap,
    this.trailingWidget,
    this.contentPadding = const EdgeInsets.symmetric(
      horizontal: 16,
      vertical: 6,
    ),
  });

  final YtmTrack track;
  final List<YtmTrack>? queueContext;
  final VoidCallback? onTap;
  final Widget? trailingWidget;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentVideoId = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack?.videoId),
    );
    final isLiked = ref.watch(
      playerControllerProvider.select(
        (s) => s.likedVideoIds.contains(track.videoId),
      ),
    );
    final isPlaying = track.isPlayable && currentVideoId == track.videoId;
    final subtitleText = _buildSubtitle();

    return InkWell(
      onTap: onTap ?? () => _handleDefaultTap(context, ref),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: contentPadding,
        child: Row(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                YtmArtwork(
                  artworkUrl: track.artworkUrl,
                  size: 52,
                  fallbackIcon: track.isCollection
                      ? Icons.album_rounded
                      : Icons.music_note_rounded,
                ),
                if (isPlaying)
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.56),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.graphic_eq_rounded,
                      color: Color(0xFFFF0033),
                      size: 24,
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: isPlaying ? FontWeight.w700 : FontWeight.w500,
                      color: isPlaying ? const Color(0xFFFF4D6D) : Colors.white,
                    ),
                  ),
                  if (subtitleText.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailingWidget != null)
              trailingWidget!
            else if (track.isPlayable)
              PopupMenuButton<_TrackMenuAction>(
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: Colors.white.withValues(alpha: 0.68),
                ),
                tooltip: 'メニュー',
                onSelected: (action) => _handleMenuAction(ref, action),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: _TrackMenuAction.playNext,
                    child: Row(
                      children: [
                        Icon(Icons.playlist_play_rounded, size: 20),
                        SizedBox(width: 10),
                        Text('次に再生'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: _TrackMenuAction.addToQueue,
                    child: Row(
                      children: [
                        Icon(Icons.queue_music_rounded, size: 20),
                        SizedBox(width: 10),
                        Text('キューに追加'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: _TrackMenuAction.toggleLike,
                    child: Row(
                      children: [
                        Icon(
                          isLiked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 20,
                          color: isLiked ? const Color(0xFFFF4D6D) : null,
                        ),
                        const SizedBox(width: 10),
                        Text(isLiked ? 'いいね解除' : 'いいね'),
                      ],
                    ),
                  ),
                ],
              )
            else if (track.isCollection)
              Icon(
                Icons.chevron_right_rounded,
                color: Colors.white.withValues(alpha: 0.54),
              ),
          ],
        ),
      ),
    );
  }

  String _buildSubtitle() {
    final parts = <String>[
      if (track.artist.isNotEmpty) track.artist,
      if (track.album != null && track.album!.isNotEmpty) track.album!,
      if (track.formattedDuration != null) track.formattedDuration!,
    ];
    if (parts.isNotEmpty) {
      return parts.join(' • ');
    }
    return track.subtitle?.trim() ?? '';
  }

  void _handleDefaultTap(BuildContext context, WidgetRef ref) {
    if (track.isCollection && track.browseId != null) {
      unawaited(
        showYtmBrowseSheet(
          context,
          title: track.title,
          browseId: track.browseId!,
        ),
      );
      return;
    }
    if (track.isPlayable) {
      unawaited(
        ref
            .read(playerControllerProvider.notifier)
            .playTrack(track, queue: queueContext),
      );
    }
  }

  void _handleMenuAction(WidgetRef ref, _TrackMenuAction action) {
    final controller = ref.read(playerControllerProvider.notifier);
    switch (action) {
      case _TrackMenuAction.playNext:
        controller.enqueueNext(track);
      case _TrackMenuAction.addToQueue:
        controller.addToQueue(track);
      case _TrackMenuAction.toggleLike:
        unawaited(controller.toggleLike(track));
    }
  }
}
