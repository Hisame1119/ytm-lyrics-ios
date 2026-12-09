import 'dart:async';
import 'dart:math' as math;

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
import '../providers/player_overlay_provider.dart';
import '../providers/player_providers.dart';

enum _VerticalDragTarget { none, collapsePlayer, drawer }

/// YouTube Music 風の操作系と Better Lyrics 準拠の動的歌詞表示を融合した全画面プレイヤー。
class FullScreenPlayerScreen extends ConsumerStatefulWidget {
  const FullScreenPlayerScreen({super.key, this.hideActiveArtwork = false});

  final bool hideActiveArtwork;

  @override
  ConsumerState<FullScreenPlayerScreen> createState() =>
      _FullScreenPlayerScreenState();
}

class _FullScreenPlayerScreenState extends ConsumerState<FullScreenPlayerScreen>
    with TickerProviderStateMixin {
  static const List<Color> _fallbackPalette = [
    Color(0xFF421526),
    Color(0xFF1F223D),
    Color(0xFF0C0E16),
  ];

  late final Ticker _syncTicker;
  late final AnimationController _drawerController;
  late final PageController _drawerPageController;
  PageController? _artworkPageController;

  double? _draggingSliderMs;
  String? _lastTrackVideoId;
  int _lastSyncedQueueIndex = -1;
  int _drawerTabIndex = 0;
  bool _isSyncingArtworkPage = false;
  bool _isSyncingDrawerPage = false;
  _VerticalDragTarget _verticalDragTarget = _VerticalDragTarget.none;

  @override
  void initState() {
    super.initState();
    _drawerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _drawerPageController = PageController(initialPage: 0);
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
    _drawerController.dispose();
    _drawerPageController.dispose();
    _artworkPageController?.dispose();
    super.dispose();
  }

  void _syncTickerState(bool isPlaying) {
    if (isPlaying && !_syncTicker.isActive) {
      _syncTicker.start();
    } else if (!isPlaying && _syncTicker.isActive) {
      _syncTicker.stop();
    }
  }

  PageController _obtainArtworkPageController(int currentIndex) {
    final safeIndex = math.max(0, currentIndex);
    final existing = _artworkPageController;
    if (existing == null) {
      _lastSyncedQueueIndex = safeIndex;
      final created = PageController(initialPage: safeIndex);
      _artworkPageController = created;
      return created;
    }

    if (_lastSyncedQueueIndex != safeIndex) {
      _lastSyncedQueueIndex = safeIndex;
      if (!existing.hasClients) {
        existing.dispose();
        final recreated = PageController(initialPage: safeIndex);
        _artworkPageController = recreated;
        return recreated;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !existing.hasClients) return;
        final currentPage = existing.page?.round();
        if (currentPage == safeIndex) return;
        _isSyncingArtworkPage = true;
        if ((currentPage != null && (currentPage - safeIndex).abs() > 1)) {
          existing.jumpToPage(safeIndex);
          _isSyncingArtworkPage = false;
        } else {
          existing
              .animateToPage(
                safeIndex,
                duration: AppMotion.medium,
                curve: AppMotion.standard,
              )
              .whenComplete(() {
                _isSyncingArtworkPage = false;
              });
        }
      });
    }

    return existing;
  }

  void _openDrawer(int tabIndex) {
    final clampedTab = tabIndex.clamp(0, 1);
    setState(() => _drawerTabIndex = clampedTab);
    if (_drawerPageController.hasClients) {
      _isSyncingDrawerPage = true;
      _drawerPageController.jumpToPage(clampedTab);
      _isSyncingDrawerPage = false;
    }
    _drawerController.animateTo(
      1.0,
      duration: const Duration(milliseconds: 300),
      curve: AppMotion.standard,
    );
  }

  void _closeDrawer() {
    _drawerController.animateTo(
      0.0,
      duration: const Duration(milliseconds: 240),
      curve: AppMotion.standard,
    );
  }

  void _selectDrawerTab(int tabIndex) {
    final clamped = tabIndex.clamp(0, 1);
    if (_drawerTabIndex != clamped) {
      setState(() => _drawerTabIndex = clamped);
    }
    if (_drawerController.value < 0.5) {
      _openDrawer(clamped);
      return;
    }
    if (_drawerPageController.hasClients) {
      _isSyncingDrawerPage = true;
      _drawerPageController
          .animateToPage(
            clamped,
            duration: AppMotion.fast,
            curve: AppMotion.standard,
          )
          .whenComplete(() {
            _isSyncingDrawerPage = false;
          });
    }
  }

  void _handleMainBodyVerticalUpdate(
    DragUpdateDetails details, {
    required double viewportHeight,
    required double drawerTravel,
    required PlayerOverlayController overlay,
    required bool allowOpenDrawer,
  }) {
    final dy = details.delta.dy;
    if (_verticalDragTarget == _VerticalDragTarget.none) {
      if (dy.abs() < 1.0) return;
      if (dy < 0 && allowOpenDrawer) {
        _verticalDragTarget = _VerticalDragTarget.drawer;
      } else if (dy > 0) {
        _verticalDragTarget = _VerticalDragTarget.collapsePlayer;
      } else {
        return;
      }
    }

    if (_verticalDragTarget == _VerticalDragTarget.drawer) {
      final safeTravel = math.max(drawerTravel, 1.0);
      _drawerController.value = (_drawerController.value - dy / safeTravel)
          .clamp(0.0, 1.0);
    } else if (_verticalDragTarget == _VerticalDragTarget.collapsePlayer) {
      overlay.dragUpdate(dy, viewportHeight);
    }
  }

  void _handleMainBodyVerticalEnd(
    DragEndDetails details, {
    required PlayerOverlayController overlay,
  }) {
    final vy = details.primaryVelocity ?? 0;
    final target = _verticalDragTarget;
    _verticalDragTarget = _VerticalDragTarget.none;

    if (target == _VerticalDragTarget.drawer) {
      if (vy < -280 || (vy <= 280 && _drawerController.value > 0.35)) {
        _openDrawer(_drawerTabIndex);
      } else {
        _closeDrawer();
      }
    } else if (target == _VerticalDragTarget.collapsePlayer) {
      overlay.dragEnd(vy);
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
                        crossAxisAlignment: WrapCrossAlignment.center,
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
                          IconButton(
                            tooltip: 'リセット',
                            onPressed: () =>
                                unawaited(notifier.resetOffsetMs()),
                            icon: const Icon(Icons.restart_alt_rounded),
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
                                  IconButton(
                                    tooltip: '再取得',
                                    onPressed: playerState.isLoadingLyrics
                                        ? null
                                        : () => unawaited(
                                            controller.retryCurrentLyrics(),
                                          ),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 20,
                                    ),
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
                                  Text(
                                    !outcome.document.hasEmbeddedTranslations
                                        ? '内蔵対訳: なし'
                                        : outcome
                                              .document
                                              .availableTranslationLanguages
                                              .isNotEmpty
                                        ? '内蔵対訳: あり (${outcome.document.availableTranslationLanguages.join(', ')})'
                                        : '内蔵対訳: あり',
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
                        '優先する対訳言語（歌詞付属のみ）',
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
                        subtitle: const Text('歌詞に付属する対訳のみ表示'),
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
    final overlay = ref.watch(playerOverlayControllerProvider);

    _syncTickerState(playerState.isPlaying);

    final track = playerState.currentTrack;
    if (track?.videoId != _lastTrackVideoId) {
      _lastTrackVideoId = track?.videoId;
      _draggingSliderMs = null;
    }

    final pendingDrawerTab = overlay.consumePendingDrawerTab();
    if (pendingDrawerTab != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openDrawer(pendingDrawerTab);
      });
    }

    if (track == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF07070B),
        appBar: AppBar(
          leading: IconButton(
            tooltip: '閉じる',
            onPressed: overlay.collapse,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
        ),
        body: const Center(child: Text('再生中の楽曲はありません')),
      );
    }

    return AnimatedBuilder(
      animation: overlay,
      builder: (context, _) {
        final showLyrics = overlay.showLyrics;
        final safePadding = MediaQuery.paddingOf(context);

        return Scaffold(
          backgroundColor: const Color(0xFF07070B),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final viewportSize = Size(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              final isWide = viewportSize.width >= 840;
              final drawerTravel = math.max(
                viewportSize.height - safePadding.top - 64.0,
                240.0,
              );

              return SizedBox.expand(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: AmbientBackgroundWidget(
                        palette: _fallbackPalette,
                        artworkProvider: resolveArtworkImageProvider(
                          track.artworkUrl,
                        ),
                        lowPowerMode: settings.lowPowerMode,
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(
                            alpha: showLyrics ? 0.34 : 0.24,
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: SafeArea(
                        child: isWide
                            ? _buildWidePlayerBody(
                                context,
                                viewportSize: viewportSize,
                                drawerTravel: drawerTravel,
                                playerState: playerState,
                                settings: settings,
                                overlay: overlay,
                                track: track,
                                showLyrics: showLyrics,
                              )
                            : _buildMobilePlayerBody(
                                context,
                                viewportSize: viewportSize,
                                drawerTravel: drawerTravel,
                                playerState: playerState,
                                settings: settings,
                                overlay: overlay,
                                track: track,
                                showLyrics: showLyrics,
                              ),
                      ),
                    ),
                    _buildQueueRelatedOverlay(
                      context,
                      viewportSize: viewportSize,
                      safePadding: safePadding,
                      drawerTravel: drawerTravel,
                      playerState: playerState,
                      track: track,
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildWidePlayerBody(
    BuildContext context, {
    required Size viewportSize,
    required double drawerTravel,
    required PlayerQueueState playerState,
    required LyricsSettingsState settings,
    required PlayerOverlayController overlay,
    required YtmTrack track,
    required bool showLyrics,
  }) {
    final artSize = PlayerArtworkLayout.computeExpandedArtworkSize(
      viewportSize,
      isWide: true,
      showLyrics: showLyrics,
    );

    if (!showLyrics) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: (details) => _handleMainBodyVerticalUpdate(
          details,
          viewportHeight: viewportSize.height,
          drawerTravel: drawerTravel,
          overlay: overlay,
          allowOpenDrawer: true,
        ),
        onVerticalDragEnd: (details) =>
            _handleMainBodyVerticalEnd(details, overlay: overlay),
        child: Column(
          children: [
            _buildTopHeaderBar(
              context,
              playerState,
              overlay,
              track,
              showCompactMeta: false,
            ),
            const SizedBox(height: 16),
            _buildSwipeableArtworkCarousel(
              playerState: playerState,
              artSize: artSize,
              borderRadius: 16,
            ),
            if (playerState.errorMessage != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _buildErrorBanner(playerState),
              ),
            const Spacer(),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTrackTitleRow(
                      context,
                      playerState,
                      track,
                      centered: true,
                    ),
                    const SizedBox(height: 14),
                    _buildScrubBar(context, playerState),
                    const SizedBox(height: 6),
                    _buildTransportControls(context, playerState),
                    const SizedBox(height: 10),
                    _buildBottomActionBar(overlay),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          flex: 5,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragUpdate: (details) => _handleMainBodyVerticalUpdate(
              details,
              viewportHeight: viewportSize.height,
              drawerTravel: drawerTravel,
              overlay: overlay,
              allowOpenDrawer: true,
            ),
            onVerticalDragEnd: (details) =>
                _handleMainBodyVerticalEnd(details, overlay: overlay),
            child: Column(
              children: [
                _buildTopHeaderBar(
                  context,
                  playerState,
                  overlay,
                  track,
                  showCompactMeta: false,
                ),
                const SizedBox(height: 20),
                _buildSwipeableArtworkCarousel(
                  playerState: playerState,
                  artSize: artSize,
                  borderRadius: 16,
                ),
                if (playerState.errorMessage != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: _buildErrorBanner(playerState),
                  ),
                const Spacer(),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildTrackTitleRow(
                          context,
                          playerState,
                          track,
                          centered: true,
                        ),
                        const SizedBox(height: 10),
                        _buildScrubBar(context, playerState),
                        _buildTransportControls(context, playerState),
                        const SizedBox(height: 4),
                        _buildBottomActionBar(overlay),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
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
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _buildLyricsPanel(context, playerState, settings),
          ),
        ),
      ],
    );
  }

  Widget _buildMobilePlayerBody(
    BuildContext context, {
    required Size viewportSize,
    required double drawerTravel,
    required PlayerQueueState playerState,
    required LyricsSettingsState settings,
    required PlayerOverlayController overlay,
    required YtmTrack track,
    required bool showLyrics,
  }) {
    if (!showLyrics) {
      final artSize = PlayerArtworkLayout.computeExpandedArtworkSize(
        viewportSize,
        isWide: false,
        showLyrics: false,
      );

      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: (details) => _handleMainBodyVerticalUpdate(
          details,
          viewportHeight: viewportSize.height,
          drawerTravel: drawerTravel,
          overlay: overlay,
          allowOpenDrawer: true,
        ),
        onVerticalDragEnd: (details) =>
            _handleMainBodyVerticalEnd(details, overlay: overlay),
        child: Column(
          children: [
            _buildTopHeaderBar(
              context,
              playerState,
              overlay,
              track,
              showCompactMeta: false,
            ),
            const SizedBox(height: 12),
            _buildSwipeableArtworkCarousel(
              playerState: playerState,
              artSize: artSize,
              borderRadius: 16,
            ),
            if (playerState.errorMessage != null)
              _buildErrorBanner(playerState),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildTrackTitleRow(
                    context,
                    playerState,
                    track,
                    centered: false,
                  ),
                  const SizedBox(height: 10),
                  _buildScrubBar(context, playerState),
                  const SizedBox(height: 4),
                  _buildTransportControls(context, playerState),
                  const SizedBox(height: 6),
                  _buildBottomActionBar(overlay),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    }

    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragUpdate: (details) {
            if (details.delta.dy > 0 || overlay.progress < 1.0) {
              overlay.dragUpdate(details.delta.dy, viewportSize.height);
            }
          },
          onVerticalDragEnd: (details) =>
              overlay.dragEnd(details.primaryVelocity ?? 0),
          child: _buildTopHeaderBar(
            context,
            playerState,
            overlay,
            track,
            showCompactMeta: true,
          ),
        ),
        if (playerState.errorMessage != null) _buildErrorBanner(playerState),
        Expanded(child: _buildLyricsPanel(context, playerState, settings)),
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragUpdate: (details) => _handleMainBodyVerticalUpdate(
            details,
            viewportHeight: viewportSize.height,
            drawerTravel: drawerTravel,
            overlay: overlay,
            allowOpenDrawer: true,
          ),
          onVerticalDragEnd: (details) =>
              _handleMainBodyVerticalEnd(details, overlay: overlay),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.38),
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildScrubBar(context, playerState),
                _buildTransportControls(context, playerState, compact: true),
                const SizedBox(height: 2),
                _buildBottomActionBar(overlay),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopHeaderBar(
    BuildContext context,
    PlayerQueueState playerState,
    PlayerOverlayController overlay,
    YtmTrack track, {
    required bool showCompactMeta,
  }) {
    final controller = ref.read(playerControllerProvider.notifier);

    if (showCompactMeta) {
      return SizedBox(
        height: PlayerArtworkLayout.headerHeight,
        child: Row(
          children: [
            const SizedBox(width: 4),
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                tooltip: '閉じる',
                padding: EdgeInsets.zero,
                onPressed: overlay.collapse,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 30,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Opacity(
              opacity: widget.hideActiveArtwork ? 0.0 : 1.0,
              child: YtmArtwork(
                artworkUrl: track.artworkUrl,
                size: 40,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SmoothContentSwitcher(
                duration: const Duration(milliseconds: 220),
                beginOffset: const Offset(0.05, 0),
                alignment: Alignment.centerLeft,
                child: Column(
                  key: ValueKey<String>('${track.videoId}:${track.title}'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      track.artist.isEmpty ? 'YouTube Music' : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _buildLikeButton(playerState, controller, track),
            IconButton(
              tooltip: '歌詞設定',
              onPressed: () => unawaited(_showOffsetSheet(context)),
              icon: const Icon(Icons.tune_rounded, color: Colors.white),
            ),
            const SizedBox(width: 4),
          ],
        ),
      );
    }

    return SizedBox(
      height: PlayerArtworkLayout.headerHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            IconButton(
              tooltip: '閉じる',
              onPressed: overlay.collapse,
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 30,
                color: Colors.white,
              ),
            ),
            Expanded(
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(2),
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
      ),
    );
  }

  Widget _buildSwipeableArtworkCarousel({
    required PlayerQueueState playerState,
    required double artSize,
    required double borderRadius,
  }) {
    final queue = playerState.queue;
    if (queue.isEmpty) {
      return SizedBox(height: artSize);
    }
    final pageController = _obtainArtworkPageController(
      playerState.currentIndex,
    );
    final controller = ref.read(playerControllerProvider.notifier);

    return SizedBox(
      height: artSize,
      child: PageView.builder(
        key: const Key('player_artwork_pageview'),
        controller: pageController,
        itemCount: queue.length,
        onPageChanged: (index) {
          if (_isSyncingArtworkPage) return;
          if (index == playerState.currentIndex) return;
          _lastSyncedQueueIndex = index;
          unawaited(controller.playQueueIndex(index));
        },
        itemBuilder: (context, index) {
          final item = queue[index];
          final isCurrent = index == playerState.currentIndex;
          return AnimatedBuilder(
            animation: pageController,
            builder: (context, child) {
              var page = playerState.currentIndex.toDouble();
              if (pageController.hasClients &&
                  pageController.position.haveDimensions) {
                page = pageController.page ?? page;
              }
              final delta = (page - index).abs().clamp(0.0, 1.0);
              final scale = 1.0 - (0.08 * delta);
              final opacity = isCurrent && widget.hideActiveArtwork
                  ? 0.0
                  : (1.0 - (0.35 * delta));
              return Center(
                child: Opacity(
                  opacity: opacity,
                  child: Transform.scale(scale: scale, child: child),
                ),
              );
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(borderRadius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: YtmArtwork(
                artworkUrl: item.artworkUrl,
                size: artSize,
                borderRadius: BorderRadius.circular(borderRadius),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTrackTitleRow(
    BuildContext context,
    PlayerQueueState playerState,
    YtmTrack track, {
    required bool centered,
  }) {
    final controller = ref.read(playerControllerProvider.notifier);
    final subtitle = [
      if (track.artist.isNotEmpty) track.artist,
      if (track.album != null && track.album!.isNotEmpty) track.album!,
    ].join(' • ');

    return SmoothContentSwitcher(
      duration: const Duration(milliseconds: 240),
      beginOffset: const Offset(0.05, 0),
      alignment: centered ? Alignment.center : Alignment.centerLeft,
      child: Row(
        key: ValueKey<String>('${track.videoId}:${track.title}'),
        children: [
          if (centered) const SizedBox(width: 44),
          Expanded(
            child: Column(
              crossAxisAlignment: centered
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: centered ? TextAlign.center : TextAlign.start,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle.isEmpty ? 'YouTube Music' : subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: centered ? TextAlign.center : TextAlign.start,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: Colors.white.withValues(alpha: 0.72)),
                ),
              ],
            ),
          ),
          _buildLikeButton(playerState, controller, track),
        ],
      ),
    );
  }

  Widget _buildLikeButton(
    PlayerQueueState playerState,
    dynamic controller,
    YtmTrack track,
  ) {
    return TactileScaleTap(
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
                scale: Tween<double>(begin: 0.72, end: 1.0).animate(animation),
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
              IconButton(
                tooltip: '再試行',
                onPressed: () => unawaited(
                  ref
                      .read(playerControllerProvider.notifier)
                      .playTrack(track, queue: playerState.queue),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLyricsPanel(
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
              const SizedBox(height: 12),
              IconButton.filledTonal(
                tooltip: '歌詞を再検索',
                onPressed: () => unawaited(controller.retryCurrentLyrics()),
                icon: const Icon(Icons.refresh_rounded),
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
          _buildLyricsIconToolbar(context, doc, settings, playerState),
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

  Widget _buildLyricsIconToolbar(
    BuildContext context,
    LyricsDocument doc,
    LyricsSettingsState settings,
    PlayerQueueState playerState,
  ) {
    final settingsNotifier = ref.read(lyricsSettingsProvider.notifier);
    final controller = ref.read(playerControllerProvider.notifier);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Row(
        children: [
          Flexible(
            child: Tooltip(
              message: '${doc.source.displayName}・${doc.syncLevel.label}',
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      doc.syncLevel == LyricsSyncLevel.syllable
                          ? Icons.graphic_eq_rounded
                          : Icons.subtitles_rounded,
                      size: 14,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        doc.source.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _PlayerToolbarIcon(
            icon: Icons.translate_rounded,
            tooltip: '対訳',
            active: settings.showTranslation,
            onPressed: () {
              settingsNotifier.toggleTranslation();
              unawaited(controller.refreshCurrentLyricsEnhancement());
            },
          ),
          _PlayerToolbarIcon(
            icon: Icons.abc_rounded,
            tooltip: '読み・ローマ字',
            active: settings.showTransliteration,
            onPressed: () {
              settingsNotifier.toggleTransliteration();
              unawaited(controller.refreshCurrentLyricsEnhancement());
            },
          ),
          _PlayerToolbarIcon(
            icon: Icons.eco_rounded,
            tooltip: '省電力モード',
            active: settings.lowPowerMode,
            onPressed: settingsNotifier.toggleLowPowerMode,
          ),
          _PlayerToolbarIcon(
            icon: Icons.av_timer_rounded,
            tooltip: '歌詞設定',
            active: settings.offsetMs != 0,
            onPressed: () => unawaited(_showOffsetSheet(context)),
          ),
          _PlayerToolbarIcon(
            icon: Icons.refresh_rounded,
            tooltip: '再取得',
            active: false,
            onPressed: playerState.isLoadingLyrics
                ? null
                : () => unawaited(controller.retryCurrentLyrics()),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActionBar(PlayerOverlayController overlay) {
    final isQueueOpen = _drawerController.value > 0.5 && _drawerTabIndex == 0;
    final isRelatedOpen = _drawerController.value > 0.5 && _drawerTabIndex == 1;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 30,
          height: 3.5,
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _BottomActionIcon(
              buttonKey: const Key('player_lyrics_toggle_btn'),
              icon: overlay.showLyrics
                  ? Icons.lyrics_rounded
                  : Icons.lyrics_outlined,
              tooltip: '歌詞',
              active: overlay.showLyrics,
              onPressed: overlay.toggleLyrics,
            ),
            _BottomActionIcon(
              buttonKey: const Key('player_queue_btn'),
              icon: Icons.queue_music_rounded,
              tooltip: '再生キュー',
              active: isQueueOpen,
              onPressed: () => _openDrawer(0),
            ),
            _BottomActionIcon(
              buttonKey: const Key('player_related_btn'),
              icon: Icons.auto_awesome_rounded,
              tooltip: '関連',
              active: isRelatedOpen,
              onPressed: () => _openDrawer(1),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildQueueRelatedOverlay(
    BuildContext context, {
    required Size viewportSize,
    required EdgeInsets safePadding,
    required double drawerTravel,
    required PlayerQueueState playerState,
    required YtmTrack track,
  }) {
    return AnimatedBuilder(
      animation: _drawerController,
      builder: (context, _) {
        final v = _drawerController.value.clamp(0.0, 1.0);
        if (v == 0.0) {
          return const SizedBox.shrink();
        }
        final controller = ref.read(playerControllerProvider.notifier);
        final sheetOffsetY = (1.0 - v) * drawerTravel;

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: _closeDrawer,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.55 * v),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: safePadding.top,
              height: 60,
              child: Opacity(
                opacity: v,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeDrawer,
                  onVerticalDragUpdate: (details) {
                    _drawerController.value =
                        (_drawerController.value -
                                details.delta.dy / math.max(drawerTravel, 1.0))
                            .clamp(0.0, 1.0);
                  },
                  onVerticalDragEnd: (details) {
                    final vy = details.primaryVelocity ?? 0;
                    if (vy > 260 ||
                        (vy >= -260 && _drawerController.value < 0.65)) {
                      _closeDrawer();
                    } else {
                      _openDrawer(_drawerTabIndex);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        YtmArtwork(
                          artworkUrl: track.artworkUrl,
                          size: 40,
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
                                style: const TextStyle(
                                  fontSize: 14,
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
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white.withValues(alpha: 0.7),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: playerState.isPlaying ? '一時停止' : '再生',
                          onPressed: () =>
                              unawaited(controller.togglePlayPause()),
                          icon: Icon(
                            playerState.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: safePadding.top + 64.0,
              bottom: 0,
              child: Transform.translate(
                offset: Offset(0, sheetOffsetY),
                child: Material(
                  color: const Color(0xF5121218),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(22),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: (details) {
                          _drawerController.value =
                              (_drawerController.value -
                                      details.delta.dy /
                                          math.max(drawerTravel, 1.0))
                                  .clamp(0.0, 1.0);
                        },
                        onVerticalDragEnd: (details) {
                          final vy = details.primaryVelocity ?? 0;
                          if (vy > 260 ||
                              (vy >= -260 && _drawerController.value < 0.65)) {
                            _closeDrawer();
                          } else {
                            _openDrawer(_drawerTabIndex);
                          }
                        },
                        child: SizedBox(
                          height: 58,
                          child: Column(
                            children: [
                              const SizedBox(height: 8),
                              Container(
                                width: 38,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.28),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      _BottomActionIcon(
                                        buttonKey: const Key(
                                          'drawer_tab_queue_btn',
                                        ),
                                        icon: Icons.queue_music_rounded,
                                        tooltip: '再生キュー',
                                        active: _drawerTabIndex == 0,
                                        onPressed: () => _selectDrawerTab(0),
                                      ),
                                      const SizedBox(width: 8),
                                      _BottomActionIcon(
                                        buttonKey: const Key(
                                          'drawer_tab_related_btn',
                                        ),
                                        icon: Icons.auto_awesome_rounded,
                                        tooltip: '関連',
                                        active: _drawerTabIndex == 1,
                                        onPressed: () => _selectDrawerTab(1),
                                      ),
                                      const Spacer(),
                                      IconButton(
                                        tooltip: 'キューを閉じる',
                                        onPressed: _closeDrawer,
                                        icon: const Icon(
                                          Icons.keyboard_arrow_down_rounded,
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
                      ),
                      const Divider(height: 1, color: Colors.white12),
                      Expanded(
                        child: PageView(
                          controller: _drawerPageController,
                          onPageChanged: (idx) {
                            if (_isSyncingDrawerPage) return;
                            setState(() => _drawerTabIndex = idx);
                          },
                          children: [
                            _buildQueueList(context, playerState),
                            _buildRelatedList(context, playerState),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildQueueList(BuildContext context, PlayerQueueState playerState) {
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
            openPlayerOnPlay: false,
            onTap: () {
              unawaited(
                ref
                    .read(playerControllerProvider.notifier)
                    .playQueueIndex(index),
              );
              _closeDrawer();
            },
          ),
        );
      },
    );
  }

  Widget _buildRelatedList(BuildContext context, PlayerQueueState playerState) {
    if (playerState.isLoadingRelated) {
      return const Center(child: CircularProgressIndicator());
    }
    if (playerState.relatedShelves.isEmpty) {
      return Center(
        child: Text(
          '関連する楽曲・プレイリストはありません',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: playerState.relatedShelves.length,
      itemBuilder: (context, index) {
        return YtmShelfSection(
          shelf: playerState.relatedShelves[index],
          openPlayerOnPlay: false,
          onTrackPlayed: _closeDrawer,
        );
      },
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
    PlayerQueueState playerState, {
    bool compact = false,
  }) {
    final controller = ref.read(playerControllerProvider.notifier);
    final playSize = compact ? 46.0 : 56.0;
    final playIconSize = compact ? 28.0 : 34.0;
    final skipIconSize = compact ? 28.0 : 32.0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          tooltip: 'シャッフル',
          onPressed: controller.toggleShuffle,
          icon: Icon(
            Icons.shuffle_rounded,
            size: compact ? 20 : 24,
            color: playerState.shuffle
                ? const Color(0xFFFF4D6D)
                : Colors.white.withValues(alpha: 0.72),
          ),
        ),
        IconButton(
          tooltip: '前の曲',
          onPressed: () => unawaited(controller.skipToPrevious()),
          icon: Icon(
            Icons.skip_previous_rounded,
            size: skipIconSize,
            color: Colors.white,
          ),
        ),
        TactileScaleTap(
          pressedScale: 0.92,
          child: SizedBox(
            width: playSize,
            height: playSize,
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
                        width: 22,
                        height: 22,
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
                        size: playIconSize,
                      ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '次の曲',
          onPressed: () => unawaited(controller.skipToNext()),
          icon: Icon(
            Icons.skip_next_rounded,
            size: skipIconSize,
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
            size: compact ? 20 : 24,
            color: playerState.repeatMode == PlayerRepeatMode.off
                ? Colors.white.withValues(alpha: 0.72)
                : const Color(0xFFFF4D6D),
          ),
        ),
      ],
    );
  }
}

class _BottomActionIcon extends StatelessWidget {
  const _BottomActionIcon({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onPressed,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: active
            ? Colors.white.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: active
              ? Colors.white.withValues(alpha: 0.36)
              : Colors.white.withValues(alpha: 0.1),
        ),
      ),
      child: IconButton(
        key: buttonKey,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(
          icon,
          size: 22,
          color: active ? Colors.white : Colors.white.withValues(alpha: 0.78),
        ),
      ),
    );
  }
}

class _PlayerToolbarIcon extends StatelessWidget {
  const _PlayerToolbarIcon({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: IconButton(
          padding: EdgeInsets.zero,
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(
            icon,
            size: 18,
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.72),
          ),
        ),
      ),
    );
  }
}
