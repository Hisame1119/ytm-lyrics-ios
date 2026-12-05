import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../lyrics/domain/lyrics_models.dart';
import '../../../lyrics/presentation/providers/lyrics_providers.dart';
import '../../../lyrics/presentation/widgets/ambient_background.dart';
import '../../../lyrics/presentation/widgets/lyrics_view.dart';
import '../../../translation/domain/translation_models.dart';
import '../../../ytm/domain/ytm_models.dart';
import '../../../ytm/presentation/widgets/ytm_artwork.dart';
import '../../../ytm/presentation/widgets/ytm_shelf_section.dart';
import '../../../ytm/presentation/widgets/ytm_track_tile.dart';
import '../../domain/player_models.dart';
import '../providers/player_providers.dart';

/// Better Lyrics 準拠の動的背景と 3 タブ（次の曲・歌詞・関連）を備えた全画面プレイヤー。
class FullScreenPlayerScreen extends ConsumerStatefulWidget {
  const FullScreenPlayerScreen({super.key});

  @override
  ConsumerState<FullScreenPlayerScreen> createState() =>
      _FullScreenPlayerScreenState();
}

class _FullScreenPlayerScreenState extends ConsumerState<FullScreenPlayerScreen>
    with SingleTickerProviderStateMixin {
  static const List<Color> _fallbackPalette = [
    Color(0xFF421526),
    Color(0xFF1F223D),
    Color(0xFF0C0E16),
  ];

  late final Ticker _syncTicker;
  int _previousTabIndex = 1;
  int _selectedTabIndex = 1; // デフォルトは「歌詞」
  double? _draggingSliderMs;
  String? _lastTrackVideoId;

  @override
  void initState() {
    super.initState();
    _syncTicker = createTicker((_) {
      if (!mounted || _draggingSliderMs != null) return;
      final playerState = ref.read(playerControllerProvider);
      if (!playerState.isPlaying || playerState.isLoadingStream) return;
      final backendPos = ref.read(audioBackendProvider).currentPositionMs;
      ref.read(playerPositionNotifierProvider).value = backendPos;
    });
  }

  @override
  void dispose() {
    _syncTicker.dispose();
    super.dispose();
  }

  void _syncTickerState(bool isPlaying) {
    if (isPlaying && !_syncTicker.isActive) {
      _syncTicker.start();
    } else if (!isPlaying && _syncTicker.isActive) {
      _syncTicker.stop();
    }
  }

  String _formatTimeMs(int ms) {
    final safeMs = ms < 0 ? 0 : ms;
    final totalSec = safeMs ~/ 1000;
    final minutes = totalSec ~/ 60;
    final seconds = totalSec % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _showOffsetSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16161D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.85;
        return Consumer(
          builder: (context, ref, _) {
            final settings = ref.watch(lyricsSettingsProvider);
            final notifier = ref.read(lyricsSettingsProvider.notifier);
            final playerState = ref.watch(playerControllerProvider);
            final controller = ref.read(playerControllerProvider.notifier);
            final outcome = playerState.lyricsOutcome;
            final sliderValue = settings.offsetMs.clamp(-2000, 2000).toDouble();

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '歌詞同期・表示設定',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: Text(
                          '${settings.offsetMs >= 0 ? '+' : ''}${settings.offsetMs} ms',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          OutlinedButton(
                            onPressed: () =>
                                unawaited(notifier.adjustOffsetMs(-50)),
                            child: const Text('-50ms'),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                unawaited(notifier.adjustOffsetMs(-10)),
                            child: const Text('-10ms'),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                unawaited(notifier.adjustOffsetMs(10)),
                            child: const Text('+10ms'),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                unawaited(notifier.adjustOffsetMs(50)),
                            child: const Text('+50ms'),
                          ),
                          TextButton(
                            onPressed: () =>
                                unawaited(notifier.resetOffsetMs()),
                            child: const Text('リセット'),
                          ),
                        ],
                      ),
                      Slider(
                        key: const Key('lyrics_offset_slider'),
                        min: -2000,
                        max: 2000,
                        divisions: 80,
                        value: sliderValue,
                        label: '${sliderValue.round()} ms',
                        onChanged: (value) =>
                            unawaited(notifier.setOffsetMs(value.round())),
                      ),
                      if (outcome != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '取得元: ${outcome.document.source.displayName} (${outcome.document.syncLevel.label})',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: playerState.isLoadingLyrics
                                        ? null
                                        : () => unawaited(
                                            controller.retryCurrentLyrics(),
                                          ),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('再取得'),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    outcome.fromCache ? '端末キャッシュ' : 'オンライン取得',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.white70,
                                    ),
                                  ),
                                  if (outcome.document.confidence
                                      case final conf?
                                      when conf.trim().isNotEmpty)
                                    Text(
                                      '一致度: $conf',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.white70,
                                      ),
                                    ),
                                ],
                              ),
                              if (outcome.attemptedProviders.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '試行経路: ${outcome.attemptedProviders.join(' → ')}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.white60,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Text(
                        '翻訳先言語',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final lang in TranslationTargetLanguage.values)
                            ChoiceChip(
                              label: Text(lang.label),
                              selected: settings.targetLanguage == lang,
                              onSelected: (selected) async {
                                if (!selected) return;
                                await notifier.setTargetLanguage(lang);
                                unawaited(
                                  controller.refreshCurrentLyricsEnhancement(),
                                );
                              },
                            ),
                        ],
                      ),
                      const Divider(height: 22, color: Colors.white12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('対訳を表示'),
                        value: settings.showTranslation,
                        onChanged: (_) {
                          notifier.toggleTranslation();
                          unawaited(
                            controller.refreshCurrentLyricsEnhancement(),
                          );
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('読み仮名・ローマ字を表示'),
                        value: settings.showTransliteration,
                        onChanged: (_) {
                          notifier.toggleTransliteration();
                          unawaited(
                            controller.refreshCurrentLyricsEnhancement(),
                          );
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('省電力モード（簡易背景・軽量アニメーション）'),
                        value: settings.lowPowerMode,
                        onChanged: (_) => notifier.toggleLowPowerMode(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final settings = ref.watch(lyricsSettingsProvider);
    _syncTickerState(playerState.isPlaying);

    final track = playerState.currentTrack;
    if (track?.videoId != _lastTrackVideoId) {
      _lastTrackVideoId = track?.videoId;
      _draggingSliderMs = null;
    }
    if (track == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('プレイヤー')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('再生中の楽曲はありません'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('戻る'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF07070B),
      body: Stack(
        children: [
          Positioned.fill(
            child: AmbientBackgroundWidget(
              palette: _fallbackPalette,
              artworkProvider: resolveArtworkImageProvider(track.artworkUrl),
              lowPowerMode: settings.lowPowerMode,
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.28),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 840) {
                  return _buildWideLayout(
                    context,
                    constraints,
                    playerState,
                    settings,
                    track,
                  );
                }
                return _buildMobileLayout(
                  context,
                  playerState,
                  settings,
                  track,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWideLayout(
    BuildContext context,
    BoxConstraints constraints,
    PlayerQueueState playerState,
    LyricsSettingsState settings,
    YtmTrack track,
  ) {
    final artSize = (constraints.maxHeight * 0.36).clamp(150.0, 290.0);

    return Column(
      children: [
        _buildTopHeaderBar(context, playerState, track, showCompactMeta: false),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: AppMotion.standard,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: playerState.errorMessage != null
                ? KeyedSubtree(
                    key: ValueKey<String>(playerState.errorMessage!),
                    child: _buildErrorBanner(playerState),
                  )
                : const SizedBox.shrink(key: ValueKey('err_none_wide')),
          ),
        ),
        Expanded(
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 12,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 280),
                            switchInCurve: AppMotion.standard,
                            switchOutCurve: AppMotion.exit,
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween<double>(
                                    begin: 0.95,
                                    end: 1.0,
                                  ).animate(animation),
                                  child: child,
                                ),
                              );
                            },
                            child: Column(
                              key: ValueKey<String>(
                                '${track.videoId}:${track.title}',
                              ),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                YtmArtwork(
                                  artworkUrl: track.artworkUrl,
                                  size: artSize,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  track.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  [
                                    if (track.artist.isNotEmpty) track.artist,
                                    if (track.album != null &&
                                        track.album!.isNotEmpty)
                                      track.album!,
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: Colors.white.withValues(
                                          alpha: 0.72,
                                        ),
                                      ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          _buildScrubBar(context, playerState),
                          const SizedBox(height: 8),
                          _buildTransportControls(context, playerState),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                width: 1,
                margin: const EdgeInsets.symmetric(vertical: 16),
                color: Colors.white.withValues(alpha: 0.12),
              ),
              Expanded(
                flex: 6,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: _buildTabSwitcher(),
                    ),
                    Expanded(
                      child: _buildSelectedTabBody(
                        context,
                        playerState,
                        settings,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileLayout(
    BuildContext context,
    PlayerQueueState playerState,
    LyricsSettingsState settings,
    YtmTrack track,
  ) {
    return Column(
      children: [
        _buildTopHeaderBar(context, playerState, track, showCompactMeta: true),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: AppMotion.standard,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: playerState.errorMessage != null
                ? KeyedSubtree(
                    key: ValueKey<String>(playerState.errorMessage!),
                    child: _buildErrorBanner(playerState),
                  )
                : const SizedBox.shrink(key: ValueKey('err_none_mobile')),
          ),
        ),
        Expanded(child: _buildSelectedTabBody(context, playerState, settings)),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.36),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildTabSwitcher(),
              const SizedBox(height: 6),
              _buildScrubBar(context, playerState),
              _buildTransportControls(context, playerState),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopHeaderBar(
    BuildContext context,
    PlayerQueueState playerState,
    YtmTrack track, {
    required bool showCompactMeta,
  }) {
    final controller = ref.read(playerControllerProvider.notifier);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: '閉じる',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 30,
              color: Colors.white,
            ),
          ),
          if (showCompactMeta)
            Expanded(
              child: SmoothContentSwitcher(
                duration: const Duration(milliseconds: 240),
                beginOffset: const Offset(0.05, 0),
                alignment: Alignment.centerLeft,
                child: Row(
                  key: ValueKey<String>('${track.videoId}:${track.title}'),
                  children: [
                    YtmArtwork(
                      artworkUrl: track.artworkUrl,
                      size: 38,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                          ),
                          Text(
                            track.artist.isEmpty
                                ? 'YouTube Music'
                                : track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.72),
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            const Spacer(),
          TactileScaleTap(
            pressedScale: 0.88,
            child: IconButton(
              tooltip: playerState.isCurrentLiked ? 'いいね解除' : 'いいね',
              onPressed: () => unawaited(controller.toggleLike(track)),
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: AppMotion.standard,
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.72,
                        end: 1.0,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: Icon(
                  playerState.isCurrentLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  key: ValueKey<bool>(playerState.isCurrentLiked),
                  color: playerState.isCurrentLiked
                      ? const Color(0xFFFF4D6D)
                      : Colors.white,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '歌詞設定',
            onPressed: () => unawaited(_showOffsetSheet(context)),
            icon: const Icon(Icons.tune_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(PlayerQueueState playerState) {
    final track = playerState.currentTrack;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFFF0033).withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: const Color(0xFFFF4D6D).withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: Color(0xFFFF9EB0),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                playerState.errorMessage ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white),
              ),
            ),
            if (track != null)
              TextButton(
                onPressed: () => unawaited(
                  ref
                      .read(playerControllerProvider.notifier)
                      .playTrack(track, queue: playerState.queue),
                ),
                child: const Text('再試行'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabSwitcher() {
    const labels = ['次の曲', '歌詞', '関連'];
    final alignX = -1.0 + _selectedTabIndex.toDouble();
    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              alignment: Alignment(alignX, 0),
              duration: const Duration(milliseconds: 240),
              curve: AppMotion.standard,
              child: FractionallySizedBox(
                widthFactor: 1 / 3,
                heightFactor: 1.0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_selectedTabIndex == i) return;
                      setState(() {
                        _previousTabIndex = _selectedTabIndex;
                        _selectedTabIndex = i;
                      });
                    },
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _selectedTabIndex == i
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: _selectedTabIndex == i
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.72),
                        ),
                        child: Text(labels[i], textAlign: TextAlign.center),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedTabBody(
    BuildContext context,
    PlayerQueueState playerState,
    LyricsSettingsState settings,
  ) {
    final isForward = _selectedTabIndex >= _previousTabIndex;
    final beginDx = isForward ? 0.05 : -0.05;
    final child = KeyedSubtree(
      key: ValueKey<int>(_selectedTabIndex),
      child: switch (_selectedTabIndex) {
        0 => _buildQueueTab(context, playerState),
        1 => _buildLyricsTab(context, playerState, settings),
        _ => _buildRelatedTab(context, playerState),
      },
    );

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == ValueKey<int>(_selectedTabIndex);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(isIncoming ? beginDx : -beginDx, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }

  Widget _buildQueueTab(BuildContext context, PlayerQueueState playerState) {
    final queue = playerState.queue;
    if (queue.isEmpty) {
      return const Center(child: Text('再生キューは空です'));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: queue.length,
      itemBuilder: (context, index) {
        final item = queue[index];
        final isActive = index == playerState.currentIndex;
        return Container(
          color: isActive ? Colors.white.withValues(alpha: 0.09) : null,
          child: YtmTrackTile(
            track: item,
            queueContext: queue,
            onTap: () => unawaited(
              ref.read(playerControllerProvider.notifier).playQueueIndex(index),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLyricsTab(
    BuildContext context,
    PlayerQueueState playerState,
    LyricsSettingsState settings,
  ) {
    final controller = ref.read(playerControllerProvider.notifier);
    final outcome = playerState.lyricsOutcome;
    final positionNotifier = ref.watch(playerPositionNotifierProvider);

    final Widget innerChild;
    if (playerState.isLoadingLyrics) {
      innerChild = const Center(
        key: ValueKey('lyrics_loading'),
        child: CircularProgressIndicator(),
      );
    } else if (outcome == null ||
        outcome.document.syncLevel == LyricsSyncLevel.none ||
        outcome.document.lines.isEmpty) {
      innerChild = Center(
        key: const ValueKey('lyrics_empty'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lyrics_outlined,
                size: 46,
                color: Colors.white.withValues(alpha: 0.62),
              ),
              const SizedBox(height: 12),
              const Text('この楽曲の歌詞はまだ登録されていません', textAlign: TextAlign.center),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () => unawaited(controller.retryCurrentLyrics()),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('歌詞を再検索'),
              ),
            ],
          ),
        ),
      );
    } else {
      final doc = outcome.document;
      innerChild = Column(
        key: ValueKey<String>('lyrics_doc_${doc.videoId}_${doc.source.name}'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${doc.source.displayName}・${doc.syncLevel.label}',
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _LyricsChipToggle(
                    label: '対訳',
                    active: settings.showTranslation,
                    onTap: () => ref
                        .read(lyricsSettingsProvider.notifier)
                        .toggleTranslation(),
                  ),
                  const SizedBox(width: 6),
                  _LyricsChipToggle(
                    label: '読み',
                    active: settings.showTransliteration,
                    onTap: () => ref
                        .read(lyricsSettingsProvider.notifier)
                        .toggleTransliteration(),
                  ),
                  const SizedBox(width: 6),
                  _LyricsChipToggle(
                    label: '省電力',
                    active: settings.lowPowerMode,
                    onTap: () => ref
                        .read(lyricsSettingsProvider.notifier)
                        .toggleLowPowerMode(),
                  ),
                  if (settings.offsetMs != 0) ...[
                    const SizedBox(width: 6),
                    _LyricsChipToggle(
                      label:
                          '${settings.offsetMs > 0 ? '+' : ''}${settings.offsetMs}ms',
                      active: true,
                      onTap: () => unawaited(_showOffsetSheet(context)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            child: LyricsView(
              document: doc,
              positionMsListenable: positionNotifier,
              offsetMs: settings.offsetMs,
              showTranslation: settings.showTranslation,
              showTransliteration: settings.showTransliteration,
              lowPowerMode: settings.lowPowerMode,
              onSeekToMs: (ms) => unawaited(controller.seekToMs(ms)),
              onRetryFetch: () => unawaited(controller.retryCurrentLyrics()),
            ),
          ),
        ],
      );
    }

    return SmoothContentSwitcher(
      alignment: Alignment.topCenter,
      child: innerChild,
    );
  }

  Widget _buildRelatedTab(BuildContext context, PlayerQueueState playerState) {
    final Widget innerChild;
    if (playerState.isLoadingRelated) {
      innerChild = const Center(
        key: ValueKey('related_loading'),
        child: CircularProgressIndicator(),
      );
    } else if (playerState.relatedShelves.isEmpty) {
      innerChild = Center(
        key: const ValueKey('related_empty'),
        child: Text(
          '関連する楽曲・プレイリストはありません',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
        ),
      );
    } else {
      innerChild = ListView.builder(
        key: ValueKey<int>(playerState.relatedShelves.length),
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: playerState.relatedShelves.length,
        itemBuilder: (context, index) {
          return StaggeredFadeSlide(
            index: index,
            beginOffset: const Offset(0, 0.04),
            child: YtmShelfSection(shelf: playerState.relatedShelves[index]),
          );
        },
      );
    }

    return SmoothContentSwitcher(
      alignment: Alignment.topCenter,
      child: innerChild,
    );
  }

  Widget _buildScrubBar(BuildContext context, PlayerQueueState playerState) {
    final positionNotifier = ref.watch(playerPositionNotifierProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final durationMs = playerState.durationMs;

    return ValueListenableBuilder<int>(
      valueListenable: positionNotifier,
      builder: (context, posMs, _) {
        final hasDuration = durationMs > 0;
        final maxMs = hasDuration ? durationMs.toDouble() : 1.0;
        final sliderVal = hasDuration
            ? (_draggingSliderMs ?? posMs.toDouble()).clamp(0.0, maxMs)
            : 0.0;
        final displayPosMs = hasDuration
            ? sliderVal.round()
            : (posMs < 0 ? 0 : posMs);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: sliderVal,
                max: maxMs,
                onChanged: hasDuration
                    ? (val) => setState(() => _draggingSliderMs = val)
                    : null,
                onChangeEnd: hasDuration
                    ? (val) {
                        setState(() => _draggingSliderMs = null);
                        unawaited(controller.seekToMs(val.round()));
                      }
                    : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatTimeMs(displayPosMs),
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                  Text(
                    _formatTimeMs(durationMs),
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTransportControls(
    BuildContext context,
    PlayerQueueState playerState,
  ) {
    final controller = ref.read(playerControllerProvider.notifier);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          tooltip: 'シャッフル',
          onPressed: controller.toggleShuffle,
          icon: Icon(
            Icons.shuffle_rounded,
            color: playerState.shuffle
                ? const Color(0xFFFF4D6D)
                : Colors.white.withValues(alpha: 0.72),
          ),
        ),
        IconButton(
          tooltip: '前の曲',
          onPressed: () => unawaited(controller.skipToPrevious()),
          icon: const Icon(
            Icons.skip_previous_rounded,
            size: 32,
            color: Colors.white,
          ),
        ),
        TactileScaleTap(
          pressedScale: 0.92,
          child: SizedBox(
            width: 56,
            height: 56,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                padding: EdgeInsets.zero,
                shape: const CircleBorder(),
              ),
              onPressed: () => unawaited(controller.togglePlayPause()),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                switchInCurve: AppMotion.standard,
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.78,
                        end: 1.0,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: playerState.isLoadingStream
                    ? const SizedBox(
                        key: ValueKey('fs_loading'),
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.black,
                        ),
                      )
                    : Icon(
                        playerState.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        key: ValueKey<bool>(playerState.isPlaying),
                        size: 34,
                      ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '次の曲',
          onPressed: () => unawaited(controller.skipToNext()),
          icon: const Icon(
            Icons.skip_next_rounded,
            size: 32,
            color: Colors.white,
          ),
        ),
        IconButton(
          tooltip: playerState.repeatMode.label,
          onPressed: controller.cycleRepeatMode,
          icon: Icon(
            playerState.repeatMode == PlayerRepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            color: playerState.repeatMode == PlayerRepeatMode.off
                ? Colors.white.withValues(alpha: 0.72)
                : const Color(0xFFFF4D6D),
          ),
        ),
      ],
    );
  }
}

class _LyricsChipToggle extends StatelessWidget {
  const _LyricsChipToggle({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? Colors.white.withValues(alpha: 0.4)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
