import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../player/presentation/providers/player_providers.dart';
import '../../domain/ytm_models.dart';
import '../providers/ytm_providers.dart';
import 'ytm_track_tile.dart';

/// アルバム・プレイリストの収録曲一覧を表示するモーダルボトムシート。
Future<void> showYtmBrowseSheet(
  BuildContext context, {
  required String title,
  required String browseId,
  String? browseParams,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF141418),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) {
      return DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        expand: false,
        builder: (context, scrollController) {
          return _YtmBrowseSheetBody(
            title: title,
            browseId: browseId,
            browseParams: browseParams,
            scrollController: scrollController,
          );
        },
      );
    },
  );
}

class _YtmBrowseSheetBody extends ConsumerStatefulWidget {
  const _YtmBrowseSheetBody({
    required this.title,
    required this.browseId,
    required this.scrollController,
    this.browseParams,
  });

  final String title;
  final String browseId;
  final String? browseParams;
  final ScrollController scrollController;

  @override
  ConsumerState<_YtmBrowseSheetBody> createState() =>
      _YtmBrowseSheetBodyState();
}

class _YtmBrowseSheetBodyState extends ConsumerState<_YtmBrowseSheetBody> {
  List<YtmTrack> _tracks = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final tracks = await ref
          .read(ytmInnerTubeClientProvider)
          .fetchBrowseTracks(widget.browseId, params: widget.browseParams);
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '読み込みに失敗しました: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final playableTracks = [
      for (final t in _tracks)
        if (t.isPlayable) t,
    ];

    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (playableTracks.isNotEmpty)
                FilledButton.icon(
                  onPressed: () {
                    unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .playQueue(playableTracks),
                    );
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('すべて再生'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SmoothContentSwitcher(
            alignment: Alignment.topCenter,
            child: _isLoading
                ? const Center(
                    key: ValueKey('sheet_loading'),
                    child: CircularProgressIndicator(),
                  )
                : _errorMessage != null
                ? Center(
                    key: const ValueKey('sheet_error'),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_errorMessage!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _load,
                            child: const Text('再試行'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _tracks.isEmpty
                ? const Center(
                    key: ValueKey('sheet_empty'),
                    child: Text('楽曲が見つかりませんでした'),
                  )
                : ListView.builder(
                    key: ValueKey<int>(_tracks.length),
                    controller: widget.scrollController,
                    itemCount: _tracks.length,
                    itemBuilder: (context, index) {
                      final track = _tracks[index];
                      return StaggeredFadeSlide(
                        index: index.clamp(0, 6),
                        beginOffset: const Offset(0, 0.04),
                        child: YtmTrackTile(
                          track: track,
                          queueContext: playableTracks,
                          onTap: track.isPlayable
                              ? () {
                                  unawaited(
                                    ref
                                        .read(playerControllerProvider.notifier)
                                        .playTrack(
                                          track,
                                          queue: playableTracks,
                                        ),
                                  );
                                  Navigator.of(context).pop();
                                }
                              : null,
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
