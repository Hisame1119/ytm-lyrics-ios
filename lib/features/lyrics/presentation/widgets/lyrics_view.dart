import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_time_utils.dart';
import '../controllers/lyrics_sync_controller.dart';
import '../painters/lyrics_line_painter.dart';
import 'unison_attribution_footer.dart';

/// ビューポートカリング・RepaintBoundary・事前レイアウトキャッシュを活用した
/// 軽量・省電力同期歌詞ビューア。
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.document,
    required this.positionMsListenable,
    this.offsetMs = 0,
    this.showTranslation = true,
    this.showTransliteration = true,
    this.lowPowerMode = false,
    this.onSeekToMs,
    this.onRetryFetch,
  });

  final LyricsDocument document;
  final ValueListenable<int> positionMsListenable;
  final int offsetMs;
  final bool showTranslation;
  final bool showTransliteration;
  final bool lowPowerMode;
  final ValueChanged<int>? onSeekToMs;
  final VoidCallback? onRetryFetch;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final ScrollController _scrollController = ScrollController();
  final LyricsScrollSyncTracker _syncTracker = LyricsScrollSyncTracker();

  final ValueNotifier<int> _activeIndexNotifier = ValueNotifier<int>(-1);
  final ValueNotifier<LyricsGapInfo?> _activeGapNotifier =
      ValueNotifier<LyricsGapInfo?>(null);
  final ValueNotifier<bool> _userScrollingNotifier = ValueNotifier<bool>(false);

  final Map<int, GlobalKey> _itemKeys = {};
  final Map<int, LyricsLineLayoutCache> _layoutCaches = {};
  final Map<int, double> _measuredHeights = {};

  Timer? _autoResumeTimer;
  double _lastLayoutWidth = -1;

  @override
  void initState() {
    super.initState();
    widget.positionMsListenable.addListener(_onPositionChanged);
    _recomputeSyncState(scrollIfNeeded: false);
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionMsListenable != widget.positionMsListenable) {
      oldWidget.positionMsListenable.removeListener(_onPositionChanged);
      widget.positionMsListenable.addListener(_onPositionChanged);
    }

    if (oldWidget.document != widget.document) {
      _clearLayoutCaches();
      _measuredHeights.clear();
      _itemKeys.clear();
      _syncTracker.reset();
      _userScrollingNotifier.value = false;
      _autoResumeTimer?.cancel();
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }

    if (oldWidget.showTranslation != widget.showTranslation ||
        oldWidget.showTransliteration != widget.showTransliteration ||
        oldWidget.lowPowerMode != widget.lowPowerMode) {
      _clearLayoutCaches();
    }

    _recomputeSyncState(scrollIfNeeded: oldWidget.offsetMs != widget.offsetMs);
  }

  @override
  void dispose() {
    _autoResumeTimer?.cancel();
    widget.positionMsListenable.removeListener(_onPositionChanged);
    _scrollController.dispose();
    _activeIndexNotifier.dispose();
    _activeGapNotifier.dispose();
    _userScrollingNotifier.dispose();
    _clearLayoutCaches();
    super.dispose();
  }

  void _clearLayoutCaches() {
    for (final cache in _layoutCaches.values) {
      cache.dispose();
    }
    _layoutCaches.clear();
  }

  void _onPositionChanged() {
    _recomputeSyncState(scrollIfNeeded: true);
  }

  void _recomputeSyncState({required bool scrollIfNeeded}) {
    final doc = widget.document;
    if (!doc.syncLevel.isSynced || doc.lines.isEmpty) {
      if (_activeIndexNotifier.value != -1) {
        _activeIndexNotifier.value = -1;
      }
      if (_activeGapNotifier.value != null) {
        _activeGapNotifier.value = null;
      }
      return;
    }

    final effectiveMs = computeEffectivePositionMs(
      widget.positionMsListenable.value,
      widget.offsetMs,
    );

    final activeChanged = _syncTracker.updatePlaybackPosition(
      doc.lines,
      effectiveMs,
    );
    if (activeChanged) {
      _activeIndexNotifier.value = _syncTracker.activeLineIndex;
      if (scrollIfNeeded && !_syncTracker.isUserScrolling) {
        _scrollToLine(_syncTracker.activeLineIndex);
      }
    }

    final gap = findActiveGap(doc.lines, effectiveMs);
    if (gap != _activeGapNotifier.value) {
      final oldAfter = _activeGapNotifier.value?.afterLineIndex;
      final newAfter = gap?.afterLineIndex;
      if (oldAfter != newAfter ||
          (gap == null) != (_activeGapNotifier.value == null)) {
        _activeGapNotifier.value = gap;
      }
    }
  }

  void _handleUserScroll() {
    _syncTracker.markUserScrolling(DateTime.now());
    if (!_userScrollingNotifier.value) {
      _userScrollingNotifier.value = true;
    }
    _autoResumeTimer?.cancel();
    _autoResumeTimer = Timer(_syncTracker.autoResumeDelay, () {
      if (!mounted) return;
      _syncTracker.resumeAutoScroll();
      _userScrollingNotifier.value = false;
      _scrollToLine(_activeIndexNotifier.value);
    });
  }

  void _returnToSync() {
    _autoResumeTimer?.cancel();
    _syncTracker.resumeAutoScroll();
    _userScrollingNotifier.value = false;
    _scrollToLine(_activeIndexNotifier.value);
  }

  void _scrollToLine(int targetIndex) {
    if (!mounted || !_scrollController.hasClients) {
      return;
    }

    if (targetIndex < 0) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    final key = _itemKeys[targetIndex];
    final itemContext = key?.currentContext;
    if (itemContext != null) {
      Scrollable.ensureVisible(
        itemContext,
        alignment: 0.30,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    // 対象行がビューポート外にいて未マウントの場合は概算オフセットへ移動後に精緻化
    var estimatedOffset = 18.0;
    for (var i = 0; i < targetIndex; i++) {
      estimatedOffset += _measuredHeights[i] ?? 76.0;
    }
    final viewportHeight = _scrollController.position.viewportDimension;
    final desired = (estimatedOffset - viewportHeight * 0.30).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );

    _scrollController
        .animateTo(
          desired,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
          if (!mounted || _syncTracker.isUserScrolling) return;
          final mountedCtx = _itemKeys[targetIndex]?.currentContext;
          if (mountedCtx != null && mountedCtx.mounted) {
            Scrollable.ensureVisible(
              mountedCtx,
              alignment: 0.30,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            );
          }
        });
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.document;

    if (doc.syncLevel == LyricsSyncLevel.instrumental) {
      return _buildStatusView(
        icon: Icons.music_note_rounded,
        title: 'インストゥルメンタル楽曲',
        subtitle: 'このトラックには歌唱歌詞が含まれていません。',
        doc: doc,
      );
    }

    if (doc.syncLevel == LyricsSyncLevel.none || doc.lines.isEmpty) {
      return _buildStatusView(
        icon: Icons.lyrics_outlined,
        title: '歌詞が見つかりませんでした',
        subtitle: 'Unison・LRCLIB・YouTube Music のいずれからも歌詞を取得できませんでした。',
        doc: doc,
        showRetry: widget.onRetryFetch != null,
      );
    }

    if (doc.syncLevel == LyricsSyncLevel.plain) {
      return _buildPlainLyricsView(doc);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = (constraints.maxWidth - 40).clamp(160.0, 720.0);
        if ((contentWidth - _lastLayoutWidth).abs() >= 1.0) {
          _lastLayoutWidth = contentWidth;
          _clearLayoutCaches();
        }

        return Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is UserScrollNotification &&
                    notification.direction != ScrollDirection.idle) {
                  _handleUserScroll();
                } else if (notification is ScrollStartNotification &&
                    notification.dragDetails != null) {
                  _handleUserScroll();
                }
                return false;
              },
              child: ListView.builder(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 96),
                // 先頭イントロ間奏インジケータ + 歌詞行 + 末尾フッター
                itemCount: doc.lines.length + 2,
                itemBuilder: (context, rawIndex) {
                  if (rawIndex == 0) {
                    return _InterludeRowSlot(
                      afterLineIndex: -1,
                      activeGapListenable: _activeGapNotifier,
                      positionMsListenable: widget.positionMsListenable,
                      offsetMs: widget.offsetMs,
                    );
                  }

                  if (rawIndex == doc.lines.length + 1) {
                    return UnisonAttributionFooter(
                      source: doc.source,
                      attribution: doc.attribution,
                      confidence: doc.confidence,
                    );
                  }

                  final lineIndex = rawIndex - 1;
                  final line = doc.lines[lineIndex];
                  final key = _itemKeys.putIfAbsent(
                    lineIndex,
                    () => GlobalKey(),
                  );

                  final isRightAlignedDuet =
                      doc.isDuet &&
                      line.agentId != null &&
                      doc.agents.indexOf(line.agentId!) % 2 == 1;

                  return Column(
                    key: key,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SyncedLyricsLineTile(
                        line: line,
                        lineIndex: lineIndex,
                        maxWidth: contentWidth,
                        isRightAlignedDuet: isRightAlignedDuet,
                        activeIndexListenable: _activeIndexNotifier,
                        userScrollingListenable: _userScrollingNotifier,
                        positionMsListenable: widget.positionMsListenable,
                        offsetMs: widget.offsetMs,
                        showTranslation: widget.showTranslation,
                        showTransliteration: widget.showTransliteration,
                        lowPowerMode: widget.lowPowerMode,
                        cacheLookup: _getOrCreateCache,
                        onHeightMeasured: (h) {
                          _measuredHeights[lineIndex] = h;
                        },
                        onTap: widget.onSeekToMs == null
                            ? null
                            : () {
                                final targetMs = math.max(
                                  0,
                                  line.startMs - widget.offsetMs,
                                );
                                _returnToSync();
                                widget.onSeekToMs!(targetMs);
                              },
                      ),
                      _InterludeRowSlot(
                        afterLineIndex: lineIndex,
                        activeGapListenable: _activeGapNotifier,
                        positionMsListenable: widget.positionMsListenable,
                        offsetMs: widget.offsetMs,
                      ),
                    ],
                  );
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: ValueListenableBuilder<bool>(
                valueListenable: _userScrollingNotifier,
                builder: (context, isUserScrolling, _) {
                  if (!isUserScrolling) {
                    return const SizedBox.shrink();
                  }
                  return Center(
                    child: FilledButton.tonalIcon(
                      onPressed: _returnToSync,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.black.withValues(alpha: 0.72),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.my_location_rounded, size: 17),
                      label: const Text(
                        '同期に戻る',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  LyricsLineLayoutCache _getOrCreateCache({
    required int lineIndex,
    required LyricsLine line,
    required double maxWidth,
    required double fontSize,
    required TextAlign textAlign,
    required bool showTranslation,
    required bool showTransliteration,
    required double baseAlpha,
    required bool enableGlow,
  }) {
    final cacheKey = Object.hash(
      lineIndex,
      baseAlpha,
      enableGlow,
      textAlign,
      showTranslation,
      showTransliteration,
    );
    final existing = _layoutCaches[cacheKey];
    if (existing != null &&
        existing.matches(
          line: line,
          maxWidth: maxWidth,
          fontSize: fontSize,
          textAlign: textAlign,
          showTranslation: showTranslation,
          showTransliteration: showTransliteration,
          baseAlpha: baseAlpha,
          enableGlow: enableGlow,
        )) {
      return existing;
    }

    existing?.dispose();
    final created = LyricsLineLayoutCache(
      line: line,
      maxWidth: maxWidth,
      fontSize: fontSize,
      textAlign: textAlign,
      showTranslation: showTranslation,
      showTransliteration: showTransliteration,
      baseAlpha: baseAlpha,
      enableGlow: enableGlow,
    );
    _layoutCaches[cacheKey] = created;
    return created;
  }

  Widget _buildPlainLyricsView(LyricsDocument doc) {
    return ListView.builder(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
      itemCount: doc.lines.length + 1,
      itemBuilder: (context, index) {
        if (index == doc.lines.length) {
          return UnisonAttributionFooter(
            source: doc.source,
            attribution: doc.attribution,
            confidence: doc.confidence,
          );
        }
        final line = doc.lines[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            line.text,
            style: TextStyle(
              fontSize: 19,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatusView({
    required IconData icon,
    required String title,
    required String subtitle,
    required LyricsDocument doc,
    bool showRetry = false,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 34,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: Colors.white.withValues(alpha: 0.68),
              ),
            ),
            if (showRetry) ...[
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: widget.onRetryFetch,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('再試行'),
              ),
            ],
            if (doc.attribution != null) ...[
              const SizedBox(height: 12),
              UnisonAttributionFooter(
                source: doc.source,
                attribution: doc.attribution,
                confidence: doc.confidence,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SyncedLyricsLineTile extends StatelessWidget {
  const _SyncedLyricsLineTile({
    required this.line,
    required this.lineIndex,
    required this.maxWidth,
    required this.isRightAlignedDuet,
    required this.activeIndexListenable,
    required this.userScrollingListenable,
    required this.positionMsListenable,
    required this.offsetMs,
    required this.showTranslation,
    required this.showTransliteration,
    required this.lowPowerMode,
    required this.cacheLookup,
    required this.onHeightMeasured,
    required this.onTap,
  });

  final LyricsLine line;
  final int lineIndex;
  final double maxWidth;
  final bool isRightAlignedDuet;
  final ValueListenable<int> activeIndexListenable;
  final ValueListenable<bool> userScrollingListenable;
  final ValueListenable<int> positionMsListenable;
  final int offsetMs;
  final bool showTranslation;
  final bool showTransliteration;
  final bool lowPowerMode;
  final LyricsLineLayoutCache Function({
    required int lineIndex,
    required LyricsLine line,
    required double maxWidth,
    required double fontSize,
    required TextAlign textAlign,
    required bool showTranslation,
    required bool showTransliteration,
    required double baseAlpha,
    required bool enableGlow,
  })
  cacheLookup;
  final ValueChanged<double> onHeightMeasured;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: activeIndexListenable,
      builder: (context, activeIndex, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: userScrollingListenable,
          builder: (context, isUserScrolling, _) {
            final isPrimaryActive = activeIndex == lineIndex;
            final currentEffectiveMs = positionMsListenable.value + offsetMs;
            final isOverlapDuetActive =
                activeIndex >= 0 &&
                !isPrimaryActive &&
                isLineInActiveWindow(line, currentEffectiveMs);
            final isActive = isPrimaryActive || isOverlapDuetActive;

            final distance = activeIndex < 0
                ? 1
                : (lineIndex - activeIndex).abs();

            final double baseAlpha;
            if (isUserScrolling) {
              baseAlpha = isActive ? 0.50 : 0.84;
            } else if (isActive) {
              baseAlpha = line.hasWordTiming ? 0.38 : 1.0;
            } else if (distance == 1) {
              baseAlpha = 0.56;
            } else if (distance == 2) {
              baseAlpha = 0.34;
            } else {
              baseAlpha = 0.20;
            }

            final textAlign = isRightAlignedDuet
                ? TextAlign.right
                : TextAlign.left;
            final cache = cacheLookup(
              lineIndex: lineIndex,
              line: line,
              maxWidth: maxWidth,
              fontSize: 25,
              textAlign: textAlign,
              showTranslation: showTranslation,
              showTransliteration: showTransliteration,
              baseAlpha: baseAlpha,
              enableGlow: !lowPowerMode,
            );

            onHeightMeasured(cache.totalHeight + 22);

            final painter = LyricsLinePainter(
              layoutCache: cache,
              isActiveLine: isActive,
              effectivePositionMs: currentEffectiveMs,
              // アクティブ行のみ毎フレーム（60/120fps）再描画し、非アクティブ行を省電力化する
              positionMsListenable: isActive ? positionMsListenable : null,
              offsetMs: offsetMs,
            );

            Widget content = SizedBox(
              width: maxWidth,
              height: cache.totalHeight,
              child: CustomPaint(painter: painter),
            );

            // 可視範囲の非アクティブ行（距離 1〜3）のみ限定的にブラーを適用する
            if (!lowPowerMode &&
                !isUserScrolling &&
                !isActive &&
                activeIndex >= 0 &&
                distance >= 1 &&
                distance <= 3) {
              final sigma = switch (distance) {
                1 => 0.7,
                2 => 1.4,
                _ => 2.1,
              };
              content = ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: content,
              );
            }

            if (!lowPowerMode) {
              content = AnimatedScale(
                scale: isActive ? 1.025 : 1.0,
                alignment: isRightAlignedDuet
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: content,
              );
            }

            return RepaintBoundary(
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(12),
                splashColor: Colors.white.withValues(alpha: 0.12),
                highlightColor: Colors.white.withValues(alpha: 0.05),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 2,
                  ),
                  child: content,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _InterludeRowSlot extends StatelessWidget {
  const _InterludeRowSlot({
    required this.afterLineIndex,
    required this.activeGapListenable,
    required this.positionMsListenable,
    required this.offsetMs,
  });

  final int afterLineIndex;
  final ValueListenable<LyricsGapInfo?> activeGapListenable;
  final ValueListenable<int> positionMsListenable;
  final int offsetMs;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LyricsGapInfo?>(
      valueListenable: activeGapListenable,
      builder: (context, gap, _) {
        if (gap == null || gap.afterLineIndex != afterLineIndex) {
          return const SizedBox.shrink();
        }
        return ValueListenableBuilder<int>(
          valueListenable: positionMsListenable,
          builder: (context, posMs, _) {
            final effective = posMs + offsetMs;
            final progress = gap.durationMs > 0
                ? ((effective - gap.startMs) / gap.durationMs).clamp(0.0, 1.0)
                : 0.0;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: List.generate(3, (dotIdx) {
                  final threshold = (dotIdx + 1) / 3.0;
                  final local = ((progress - dotIdx / 3.0) * 3.0).clamp(
                    0.0,
                    1.0,
                  );
                  final active = progress >= threshold - 0.33;
                  final scale = active ? (0.85 + 0.35 * local) : 0.8;
                  final alpha = active ? (0.35 + 0.65 * local) : 0.24;
                  return Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Transform.scale(
                      scale: scale,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: alpha),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  );
                }),
              ),
            );
          },
        );
      },
    );
  }
}
