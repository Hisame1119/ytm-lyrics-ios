import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import 'ytm_artwork.dart';
import 'ytm_browse_sheet.dart';
import 'ytm_track_tile.dart';

/// 棚レイアウトの表示スタイル。
enum YtmShelfLayout { carousel, list }

/// Home / Explore / Related 画面で使用する棚セクションウィジェット。
class YtmShelfSection extends ConsumerWidget {
  const YtmShelfSection({
    super.key,
    required this.shelf,
    this.layout = YtmShelfLayout.carousel,
    this.onTrackPlayed,
  });

  final YtmShelf shelf;
  final YtmShelfLayout layout;
  final VoidCallback? onTrackPlayed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (shelf.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final playableItems = [
      for (final item in shelf.items)
        if (item.isPlayable) item,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  shelf.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              if (shelf.browseId != null && shelf.browseId!.isNotEmpty)
                TextButton(
                  onPressed: () {
                    unawaited(
                      showYtmBrowseSheet(
                        context,
                        title: shelf.title,
                        browseId: shelf.browseId!,
                        browseParams: shelf.browseParams,
                      ),
                    );
                  },
                  child: const Text('すべて表示'),
                ),
            ],
          ),
        ),
        if (layout == YtmShelfLayout.list)
          Column(
            children: [
              for (var i = 0; i < shelf.items.length; i++)
                StaggeredFadeSlide(
                  index: i,
                  beginOffset: const Offset(0, 0.04),
                  child: YtmTrackTile(
                    track: shelf.items[i],
                    queueContext: playableItems,
                    onTap: shelf.items[i].isPlayable
                        ? () {
                            unawaited(
                              ref
                                  .read(playerControllerProvider.notifier)
                                  .playTrack(
                                    shelf.items[i],
                                    queue: playableItems,
                                  ),
                            );
                            onTrackPlayed?.call();
                          }
                        : null,
                  ),
                ),
            ],
          )
        else
          SizedBox(
            height: 204,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: shelf.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final item = shelf.items[index];
                return StaggeredFadeSlide(
                  index: index,
                  beginOffset: const Offset(0.06, 0),
                  child: _ShelfCarouselCard(
                    item: item,
                    queueContext: playableItems,
                    onTrackPlayed: onTrackPlayed,
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _ShelfCarouselCard extends ConsumerWidget {
  const _ShelfCarouselCard({
    required this.item,
    required this.queueContext,
    this.onTrackPlayed,
  });

  final YtmTrack item;
  final List<YtmTrack> queueContext;
  final VoidCallback? onTrackPlayed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentVideoId = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack?.videoId),
    );
    final isCurrent = item.isPlayable && currentVideoId == item.videoId;
    final sub = item.artist.isNotEmpty
        ? item.artist
        : (item.subtitle?.trim() ?? '');

    return TactileScaleTap(
      pressedScale: 0.96,
      child: SizedBox(
        width: 142,
        child: InkWell(
          onTap: () {
            if (item.isCollection && item.browseId != null) {
              unawaited(
                showYtmBrowseSheet(
                  context,
                  title: item.title,
                  browseId: item.browseId!,
                ),
              );
              return;
            }
            if (item.isPlayable) {
              unawaited(
                ref
                    .read(playerControllerProvider.notifier)
                    .playTrack(item, queue: queueContext),
              );
              onTrackPlayed?.call();
            }
          },
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    YtmArtwork(
                      artworkUrl: item.artworkUrl,
                      size: 134,
                      borderRadius: BorderRadius.circular(12),
                      fallbackIcon: item.isCollection
                          ? Icons.album_rounded
                          : Icons.music_note_rounded,
                    ),
                    if (isCurrent)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.52),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.graphic_eq_rounded,
                              color: Color(0xFFFF0033),
                              size: 32,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                    color: isCurrent ? const Color(0xFFFF4D6D) : Colors.white,
                  ),
                ),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Colors.white.withValues(alpha: 0.62)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
