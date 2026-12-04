import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers/lyrics_repository.dart';
import '../../data/sample/sample_lyrics_data.dart';
import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_time_utils.dart';
import '../providers/lyrics_providers.dart';
import '../widgets/ambient_background.dart';
import '../widgets/lyrics_view.dart';

/// Phase 1 検証・調整用の没入型同期歌詞プレイグラウンド画面。
class LyricsPlaygroundScreen extends ConsumerStatefulWidget {
  const LyricsPlaygroundScreen({super.key});

  @override
  ConsumerState<LyricsPlaygroundScreen> createState() =>
      _LyricsPlaygroundScreenState();
}

class _LyricsPlaygroundScreenState extends ConsumerState<LyricsPlaygroundScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _playbackTicker;
  final ValueNotifier<int> _positionMsNotifier = ValueNotifier<int>(0);

  int _selectedDemoIndex = 0;
  LyricsDocument? _liveDocument;
  LyricsFetchOutcome? _liveOutcome;
  bool _isFetchingLive = false;
  String? _liveFetchError;

  bool _isPlaying = true;
  bool _isLooping = true;
  bool _showOffsetControls = false;
  int _durationMs = 32000;
  Duration? _lastTickElapsed;

  @override
  void initState() {
    super.initState();
    _durationMs = SampleLyricsData.tracks.first.durationMs;
    _playbackTicker = createTicker(_onPlaybackTick);
    if (_isPlaying) {
      _playbackTicker.start();
    }
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(lyricsSettingsProvider.notifier)
          .loadOffsetForTrack(_currentDemo.query.storageKey);
    });
  }

  @override
  void dispose() {
    _playbackTicker.dispose();
    _positionMsNotifier.dispose();
    super.dispose();
  }

  SampleDemoTrack get _currentDemo =>
      SampleLyricsData.tracks[_selectedDemoIndex];

  LyricsDocument get _activeDocument =>
      _liveDocument ?? _currentDemo.buildDocument();

  List<Color> get _activePalette {
    if (_liveDocument != null) {
      return const [Color(0xFF1E1B4B), Color(0xFF7E22CE), Color(0xFF0F766E)];
    }
    return _currentDemo.palette;
  }

  void _loadDemoTrack(int index, {bool autoPlay = true}) {
    final track = SampleLyricsData.tracks[index];
    setState(() {
      _selectedDemoIndex = index;
      _liveDocument = null;
      _liveOutcome = null;
      _liveFetchError = null;
      _durationMs = track.durationMs;
      _isPlaying = autoPlay;
    });
    _positionMsNotifier.value = 0;
    _lastTickElapsed = null;

    if (autoPlay && !_playbackTicker.isActive) {
      _playbackTicker.start();
    } else if (!autoPlay && _playbackTicker.isActive) {
      _playbackTicker.stop();
    }

    ref
        .read(lyricsSettingsProvider.notifier)
        .loadOffsetForTrack(track.query.storageKey);
  }

  void _onPlaybackTick(Duration elapsed) {
    if (!_isPlaying) {
      _lastTickElapsed = elapsed;
      return;
    }
    final prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    if (prev == null) return;

    final deltaMs = (elapsed - prev).inMilliseconds;
    if (deltaMs <= 0) return;

    final next = _positionMsNotifier.value + deltaMs;
    if (next >= _durationMs) {
      if (_isLooping) {
        _positionMsNotifier.value = 0;
      } else {
        _positionMsNotifier.value = _durationMs;
        setState(() {
          _isPlaying = false;
        });
        _playbackTicker.stop();
      }
    } else {
      _positionMsNotifier.value = next;
    }
  }

  void _togglePlayPause() {
    setState(() {
      _isPlaying = !_isPlaying;
    });
    _lastTickElapsed = null;
    if (_isPlaying) {
      if (_positionMsNotifier.value >= _durationMs) {
        _positionMsNotifier.value = 0;
      }
      if (!_playbackTicker.isActive) {
        _playbackTicker.start();
      }
    } else {
      if (_playbackTicker.isActive) {
        _playbackTicker.stop();
      }
    }
  }

  void _seekToMs(int ms) {
    _positionMsNotifier.value = ms.clamp(0, _durationMs);
  }

  Future<void> _openLiveFetchDialog() async {
    final videoIdController = TextEditingController(text: 'Ugr4KKK_SqY');
    final titleController = TextEditingController(text: 'Explorer');
    final artistController = TextEditingController(
      text: 'Justice, Connan Mockasin',
    );
    final durationController = TextEditingController(text: '250');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF18181F),
          title: const Text('実 API 歌詞取得テスト'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unison (videoId) → LRCLIB の優先順で実データを取得します。',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: videoIdController,
                  decoration: const InputDecoration(
                    labelText: 'YouTube videoId（Unison 優先用）',
                    hintText: '例: Ugr4KKK_SqY',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: '曲名（LRCLIB フォールバック用）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: artistController,
                  decoration: const InputDecoration(
                    labelText: 'アーティスト名',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: durationController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '再生時間（秒・任意）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('取得する'),
            ),
          ],
        );
      },
    );

    final query = LyricsQuery(
      videoId: videoIdController.text.trim(),
      title: titleController.text.trim(),
      artist: artistController.text.trim(),
      durationSeconds: int.tryParse(durationController.text.trim()),
    );

    videoIdController.dispose();
    titleController.dispose();
    artistController.dispose();
    durationController.dispose();

    if (confirmed != true || !mounted) {
      return;
    }

    await _fetchLiveLyrics(query);
  }

  Future<void> _fetchLiveLyrics(LyricsQuery query) async {
    setState(() {
      _isFetchingLive = true;
      _liveFetchError = null;
    });

    try {
      final repo = ref.read(lyricsRepositoryProvider);
      final outcome = await repo.getLyrics(query, forceRefresh: true);
      if (!mounted) return;

      final doc = outcome.document;
      final durationFromLyrics = doc.totalDurationMs;
      final fallbackDuration = (query.durationSeconds ?? 180) * 1000;
      final effectiveDuration = math.max(
        10000,
        math.max(durationFromLyrics + 3000, fallbackDuration),
      );

      setState(() {
        _liveOutcome = outcome;
        _liveDocument = doc;
        _isFetchingLive = false;
        _durationMs = effectiveDuration;
      });
      _positionMsNotifier.value = 0;

      await ref
          .read(lyricsSettingsProvider.notifier)
          .loadOffsetForTrack(query.storageKey);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isFetchingLive = false;
        _liveFetchError = '取得に失敗しました: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(lyricsSettingsProvider);
    final settingsNotifier = ref.read(lyricsSettingsProvider.notifier);
    final doc = _activeDocument;

    return Scaffold(
      backgroundColor: const Color(0xFF09090D),
      body: Stack(
        children: [
          AmbientBackgroundWidget(
            palette: _activePalette,
            lowPowerMode: settings.lowPowerMode,
          ),
          SafeArea(
            child: Column(
              children: [
                _buildTopBar(
                  doc: doc,
                  settings: settings,
                  settingsNotifier: settingsNotifier,
                ),
                _buildDemoSelectorRow(),
                if (_liveOutcome != null) _buildLiveFetchBanner(_liveOutcome!),
                if (_liveFetchError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      _liveFetchError!,
                      style: const TextStyle(
                        color: Color(0xFFFCA5A5),
                        fontSize: 12,
                      ),
                    ),
                  ),
                Expanded(
                  child: _isFetchingLive
                      ? const Center(child: CircularProgressIndicator())
                      : LyricsView(
                          document: doc,
                          positionMsListenable: _positionMsNotifier,
                          offsetMs: settings.offsetMs,
                          showTranslation: settings.showTranslation,
                          showTransliteration: settings.showTransliteration,
                          lowPowerMode: settings.lowPowerMode,
                          onSeekToMs: _seekToMs,
                          onRetryFetch: _liveDocument != null
                              ? () => _fetchLiveLyrics(
                                  LyricsQuery(
                                    videoId: doc.videoId,
                                    title: doc.title,
                                    artist: doc.artist,
                                    album: doc.album,
                                  ),
                                )
                              : null,
                        ),
                ),
                if (_showOffsetControls)
                  _buildOffsetPanel(settings, settingsNotifier),
                _buildPlayerDock(settings),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar({
    required LyricsDocument doc,
    required LyricsSettingsState settings,
    required LyricsSettingsNotifier settingsNotifier,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_activePalette.first, _activePalette.last],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: const Icon(
              Icons.album_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doc.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        doc.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${doc.source.displayName} · ${doc.syncLevel.label}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '翻訳表示',
            onPressed: settingsNotifier.toggleTranslation,
            icon: Icon(
              Icons.translate_rounded,
              size: 20,
              color: settings.showTranslation
                  ? const Color(0xFF93C5FD)
                  : Colors.white.withValues(alpha: 0.50),
            ),
          ),
          IconButton(
            tooltip: 'ローマ字表示',
            onPressed: settingsNotifier.toggleTransliteration,
            icon: Icon(
              Icons.abc_rounded,
              size: 22,
              color: settings.showTransliteration
                  ? const Color(0xFF93C5FD)
                  : Colors.white.withValues(alpha: 0.50),
            ),
          ),
          IconButton(
            tooltip: '省電力モード',
            onPressed: settingsNotifier.toggleLowPowerMode,
            icon: Icon(
              settings.lowPowerMode
                  ? Icons.battery_saver_rounded
                  : Icons.bolt_rounded,
              size: 20,
              color: settings.lowPowerMode
                  ? const Color(0xFF86EFAC)
                  : Colors.white.withValues(alpha: 0.72),
            ),
          ),
          IconButton(
            tooltip: 'タイミングオフセット調整',
            onPressed: () {
              setState(() {
                _showOffsetControls = !_showOffsetControls;
              });
            },
            icon: Icon(
              Icons.tune_rounded,
              size: 20,
              color: _showOffsetControls || settings.offsetMs != 0
                  ? const Color(0xFFFCD34D)
                  : Colors.white.withValues(alpha: 0.72),
            ),
          ),
          IconButton(
            tooltip: '実 API 取得テスト',
            onPressed: _openLiveFetchDialog,
            icon: const Icon(
              Icons.cloud_download_outlined,
              size: 20,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDemoSelectorRow() {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: SampleLyricsData.tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final track = SampleLyricsData.tracks[index];
          final selected = _liveDocument == null && _selectedDemoIndex == index;
          return ChoiceChip(
            label: Text(
              track.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected
                    ? Colors.black
                    : Colors.white.withValues(alpha: 0.86),
              ),
            ),
            selected: selected,
            selectedColor: Colors.white,
            backgroundColor: Colors.white.withValues(alpha: 0.10),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
            visualDensity: VisualDensity.compact,
            onSelected: (_) => _loadDemoTrack(index, autoPlay: true),
          );
        },
      ),
    );
  }

  Widget _buildLiveFetchBanner(LyricsFetchOutcome outcome) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '試行プロバイダ: ${outcome.attemptedProviders.join(' → ')}'
              '${outcome.fromCache ? '（キャッシュ）' : ''}',
              style: TextStyle(
                fontSize: 11.5,
                color: Colors.white.withValues(alpha: 0.70),
              ),
            ),
          ),
          TextButton(
            onPressed: () => _loadDemoTrack(_selectedDemoIndex, autoPlay: true),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: const Color(0xFF93C5FD),
            ),
            child: const Text('デモに戻す', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildOffsetPanel(
    LyricsSettingsState settings,
    LyricsSettingsNotifier notifier,
  ) {
    final sign = settings.offsetMs > 0 ? '+' : '';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _OffsetButton(
            label: '-100ms',
            onPressed: () => notifier.adjustOffsetMs(-100),
          ),
          _OffsetButton(
            label: '-50ms',
            onPressed: () => notifier.adjustOffsetMs(-50),
          ),
          InkWell(
            onTap: notifier.resetOffsetMs,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                'オフセット: $sign${settings.offsetMs}ms',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFCD34D),
                ),
              ),
            ),
          ),
          _OffsetButton(
            label: '+50ms',
            onPressed: () => notifier.adjustOffsetMs(50),
          ),
          _OffsetButton(
            label: '+100ms',
            onPressed: () => notifier.adjustOffsetMs(100),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayerDock(LyricsSettingsState settings) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: 0.65),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<int>(
            valueListenable: _positionMsNotifier,
            builder: (context, posMs, _) {
              final clamped = posMs.clamp(0, _durationMs);
              return Column(
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: clamped.toDouble(),
                      min: 0,
                      max: _durationMs.toDouble(),
                      onChanged: (v) => _seekToMs(v.round()),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          formatDurationMs(clamped),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ),
                        if (settings.offsetMs != 0)
                          Text(
                            'Offset ${settings.offsetMs > 0 ? '+' : ''}${settings.offsetMs}ms',
                            style: TextStyle(
                              fontSize: 11,
                              color: const Color(0xFFFCD34D)
                                  .withValues(alpha: 0.88),
                            ),
                          ),
                        Text(
                          formatDurationMs(_durationMs),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '前のデモ',
                onPressed: () {
                  final prev =
                      (_selectedDemoIndex -
                          1 +
                          SampleLyricsData.tracks.length) %
                      SampleLyricsData.tracks.length;
                  _loadDemoTrack(prev, autoPlay: true);
                },
                icon: const Icon(
                  Icons.skip_previous_rounded,
                  size: 30,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 14),
              FilledButton(
                onPressed: _togglePlayPause,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(14),
                ),
                child: Icon(
                  _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              IconButton(
                tooltip: '次のデモ',
                onPressed: () {
                  final next =
                      (_selectedDemoIndex + 1) % SampleLyricsData.tracks.length;
                  _loadDemoTrack(next, autoPlay: true);
                },
                icon: const Icon(
                  Icons.skip_next_rounded,
                  size: 30,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'ループ再生',
                onPressed: () {
                  setState(() {
                    _isLooping = !_isLooping;
                  });
                },
                icon: Icon(
                  Icons.repeat_rounded,
                  size: 20,
                  color: _isLooping
                      ? const Color(0xFF93C5FD)
                      : Colors.white.withValues(alpha: 0.45),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OffsetButton extends StatelessWidget {
  const _OffsetButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}
