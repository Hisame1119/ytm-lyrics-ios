import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/lyrics/presentation/providers/lyrics_providers.dart';
import 'ui_motion.dart';

/// 設定で有効化された場合のみ画面右上に表示されるリアルタイム フレームタイミング計測オーバーレイ。
class FrameTimingOverlay extends ConsumerStatefulWidget {
  const FrameTimingOverlay({super.key});

  @override
  ConsumerState<FrameTimingOverlay> createState() => _FrameTimingOverlayState();
}

class _FrameTimingOverlayState extends ConsumerState<FrameTimingOverlay> {
  static const int _maxSamples = 30;
  static const Duration _uiRefreshInterval = Duration(milliseconds: 250);

  final List<_FrameSample> _samples = [];
  final List<int> _frameIntervalsUs = [];
  bool _registered = false;
  int? _lastVsyncStartUs;
  DateTime _lastUiRefresh = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    final initialEnabled = ref
        .read(lyricsSettingsProvider)
        .showPerformanceOverlay;
    _setCallbackRegistration(initialEnabled);
  }

  @override
  void dispose() {
    _setCallbackRegistration(false);
    super.dispose();
  }

  void _setCallbackRegistration(bool enable) {
    if (enable && !_registered) {
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
      _registered = true;
    } else if (!enable && _registered) {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _registered = false;
      _samples.clear();
      _frameIntervalsUs.clear();
      _lastVsyncStartUs = null;
    }
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || !_registered || timings.isEmpty) {
      return;
    }

    for (final timing in timings) {
      _samples.add(
        _FrameSample(
          buildUs: timing.buildDuration.inMicroseconds,
          rasterUs: timing.rasterDuration.inMicroseconds,
          totalUs: timing.totalSpan.inMicroseconds,
        ),
      );
      if (_samples.length > _maxSamples) {
        _samples.removeAt(0);
      }

      final vsyncUs = timing.timestampInMicroseconds(FramePhase.vsyncStart);
      final prev = _lastVsyncStartUs;
      if (prev != null && vsyncUs > prev) {
        final deltaUs = vsyncUs - prev;
        // アイドル待機を跨いだ大きなギャップは FPS 平均から除外する
        if (deltaUs < 350000) {
          _frameIntervalsUs.add(deltaUs);
          if (_frameIntervalsUs.length > _maxSamples) {
            _frameIntervalsUs.removeAt(0);
          }
        }
      }
      _lastVsyncStartUs = vsyncUs;
    }

    final now = DateTime.now();
    if (now.difference(_lastUiRefresh) >= _uiRefreshInterval && mounted) {
      _lastUiRefresh = now;
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(
      lyricsSettingsProvider.select((s) => s.showPerformanceOverlay),
    );
    ref.listen<bool>(
      lyricsSettingsProvider.select((s) => s.showPerformanceOverlay),
      (_, next) => _setCallbackRegistration(next),
    );

    final safeTop = MediaQuery.paddingOf(context).top;
    final topOffset = safeTop >= 44.0 ? safeTop - 9.0 : safeTop + 2.0;

    return IgnorePointer(
      child: AnimatedSwitcher(
        duration: AppMotion.fast,
        switchInCurve: AppMotion.standard,
        switchOutCurve: AppMotion.exit,
        child: !enabled
            ? const SizedBox.shrink(key: ValueKey('frame_timing_off'))
            : Builder(
                key: const ValueKey('frame_timing_on'),
                builder: (context) {
                  final metrics = _computeMetrics();
                  final Color statusColor;
                  if (metrics.fps >= 55 &&
                      metrics.avgBuildMs + metrics.avgRasterMs < 16.7) {
                    statusColor = const Color(0xFF4ADE80);
                  } else if (metrics.fps >= 40) {
                    statusColor = const Color(0xFFFBBF24);
                  } else {
                    statusColor = const Color(0xFFF87171);
                  }
                  return Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(top: topOffset),
                      child: DecoratedBox(
                        key: const Key('frame_timing_overlay_pill'),
                        decoration: BoxDecoration(
                          color: const Color(0xBD0D0E14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.45),
                            width: 0.8,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          child: DefaultTextStyle(
                            style: const TextStyle(
                              fontSize: 9.5,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              fontFeatures: [FontFeature.tabularFigures()],
                              decoration: TextDecoration.none,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: statusColor,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '${metrics.fps.toStringAsFixed(1)} FPS',
                                  style: TextStyle(color: statusColor),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${metrics.avgBuildMs.toStringAsFixed(1)}/${metrics.avgRasterMs.toStringAsFixed(1)}ms',
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  _OverlayMetrics _computeMetrics() {
    if (_samples.isEmpty) {
      return const _OverlayMetrics(
        fps: 60.0,
        avgBuildMs: 0.0,
        avgRasterMs: 0.0,
      );
    }

    var sumBuildUs = 0;
    var sumRasterUs = 0;
    var sumTotalUs = 0;
    for (final s in _samples) {
      sumBuildUs += s.buildUs;
      sumRasterUs += s.rasterUs;
      sumTotalUs += s.totalUs;
    }

    final count = _samples.length;
    final avgBuildMs = (sumBuildUs / count) / 1000.0;
    final avgRasterMs = (sumRasterUs / count) / 1000.0;
    final avgTotalMs = (sumTotalUs / count) / 1000.0;

    final double fps;
    if (_frameIntervalsUs.isNotEmpty) {
      var sumInterval = 0;
      for (final d in _frameIntervalsUs) {
        sumInterval += d;
      }
      final avgIntervalMs = (sumInterval / _frameIntervalsUs.length) / 1000.0;
      fps = (1000.0 / math.max(avgIntervalMs, 1000.0 / 120.0)).clamp(
        1.0,
        120.0,
      );
    } else {
      fps = (1000.0 / math.max(avgTotalMs, 16.6667)).clamp(1.0, 120.0);
    }

    return _OverlayMetrics(
      fps: fps,
      avgBuildMs: avgBuildMs,
      avgRasterMs: avgRasterMs,
    );
  }
}

class _FrameSample {
  const _FrameSample({
    required this.buildUs,
    required this.rasterUs,
    required this.totalUs,
  });

  final int buildUs;
  final int rasterUs;
  final int totalUs;
}

class _OverlayMetrics {
  const _OverlayMetrics({
    required this.fps,
    required this.avgBuildMs,
    required this.avgRasterMs,
  });

  final double fps;
  final double avgBuildMs;
  final double avgRasterMs;
}
