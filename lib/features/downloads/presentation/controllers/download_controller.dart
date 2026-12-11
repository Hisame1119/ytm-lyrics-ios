import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../lyrics/data/providers/lyrics_repository.dart';
import '../../../lyrics/domain/lyrics_models.dart';
import '../../../lyrics/presentation/providers/lyrics_providers.dart';
import '../../../ytm/data/ytm_innertube_client.dart';
import '../../../ytm/domain/ytm_models.dart';
import '../../../ytm/presentation/providers/ytm_providers.dart';
import '../../../ytm/presentation/widgets/ytm_artwork.dart';
import '../../data/offline_media_store.dart';
import '../../domain/download_models.dart';
import '../providers/download_providers.dart';

/// ダウンロード済みのバイナリ取得関数（テスト差し替え可能）。
typedef DownloadBytesFetcher =
    Future<({Uint8List bytes, String? contentType})> Function(
      String url, {
      Map<String, String> headers,
      CancelToken? cancelToken,
      void Function(int received, int total)? onReceiveProgress,
    });

/// オフライン保存（音声・ジャケット・同期歌詞）のキュー・進捗・削除を管理するコントローラ。
class DownloadController extends Notifier<DownloadsState> {
  static const int _maxConcurrent = 2;

  late YtmApiClient _api;
  late OfflineMediaStore _store;
  late LyricsRepository _lyricsRepository;
  late DownloadBytesFetcher _fetchBytes;

  final List<YtmTrack> _pendingQueue = <YtmTrack>[];
  final Map<String, CancelToken> _cancelTokens = {};
  final Set<String> _runningIds = {};
  final Set<String> _deletedDuringLoad = {};
  bool _clearedDuringLoad = false;

  @override
  DownloadsState build() {
    _api = ref.watch(ytmInnerTubeClientProvider);
    _store = ref.watch(offlineMediaStoreProvider);
    _lyricsRepository = ref.watch(lyricsRepositoryProvider);
    _fetchBytes = ref.watch(downloadBytesFetcherProvider);

    ref.onDispose(_disposeResources);
    unawaited(_loadSavedRecords());

    return const DownloadsState();
  }

  void _disposeResources() {
    for (final token in _cancelTokens.values) {
      if (!token.isCancelled) {
        token.cancel('disposed');
      }
    }
    _cancelTokens.clear();
    _pendingQueue.clear();
    _runningIds.clear();
  }

  Future<void> _loadSavedRecords() async {
    try {
      final records = await _store.listRecords();
      if (!ref.mounted) return;
      if (_clearedDuringLoad) {
        state = state.copyWith(isLoaded: true);
        return;
      }
      final items = <String, DownloadedTrackRecord>{};
      final artworkUrls = <String, String>{};
      for (final rec in records) {
        if (rec.videoId.isEmpty || _deletedDuringLoad.contains(rec.videoId)) {
          continue;
        }
        items[rec.videoId] = rec;
        if (rec.artworkSizeBytes > 0) {
          final resolvedArt = await _store.resolveArtworkUrl(rec.videoId);
          if (resolvedArt != null && resolvedArt.isNotEmpty) {
            artworkUrls[rec.videoId] = resolvedArt;
          }
        }
      }
      if (!ref.mounted) return;
      if (_clearedDuringLoad) {
        state = state.copyWith(isLoaded: true);
        return;
      }
      for (final deletedId in _deletedDuringLoad) {
        items.remove(deletedId);
        artworkUrls.remove(deletedId);
      }
      state = state.copyWith(
        items: {...items, ...state.items},
        offlineArtworkUrls: {...artworkUrls, ...state.offlineArtworkUrls},
        isLoaded: true,
      );
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(isLoaded: true);
      }
    }
  }

  /// 単曲をオフライン保存キューに追加する。
  Future<void> downloadTrack(YtmTrack track) async {
    if (!track.isPlayable) return;
    final id = track.videoId;
    if (state.isDownloaded(id) || state.isDownloading(id)) {
      return;
    }

    final nextTasks = Map<String, DownloadProgress>.from(state.activeTasks);
    nextTasks[id] = DownloadProgress(
      track: track,
      status: DownloadTaskStatus.queued,
      progress: 0.0,
    );
    state = state.copyWith(activeTasks: nextTasks);
    _pendingQueue.add(track);
    _pumpQueue();
  }

  /// 複数曲（アルバム・プレイリスト・いいね一覧など）を一括ダウンロードする。
  Future<int> downloadTracks(List<YtmTrack> tracks) async {
    var added = 0;
    final nextTasks = Map<String, DownloadProgress>.from(state.activeTasks);
    for (final track in tracks) {
      if (!track.isPlayable) continue;
      final id = track.videoId;
      final existingTask = nextTasks[id];
      final alreadyActive =
          existingTask != null &&
          (existingTask.status == DownloadTaskStatus.queued ||
              existingTask.status == DownloadTaskStatus.downloading);
      if (state.isDownloaded(id) || alreadyActive) {
        continue;
      }
      nextTasks[id] = DownloadProgress(
        track: track,
        status: DownloadTaskStatus.queued,
        progress: 0.0,
      );
      _pendingQueue.add(track);
      added++;
    }
    if (added > 0) {
      state = state.copyWith(activeTasks: nextTasks);
      _pumpQueue();
    }
    return added;
  }

  /// 実行中または待機中のダウンロードをキャンセルする。
  void cancelDownload(String videoId) {
    _pendingQueue.removeWhere((t) => t.videoId == videoId);
    final token = _cancelTokens.remove(videoId);
    if (token != null && !token.isCancelled) {
      token.cancel('cancelled');
    }
    if (state.activeTasks.containsKey(videoId)) {
      final nextTasks = Map<String, DownloadProgress>.from(state.activeTasks)
        ..remove(videoId);
      state = state.copyWith(activeTasks: nextTasks);
    }
  }

  /// 保存済み 1 曲を削除する。
  Future<void> deleteDownload(String videoId) async {
    _deletedDuringLoad.add(videoId);
    cancelDownload(videoId);
    await _store.deleteTrack(videoId);
    if (!ref.mounted) return;
    final nextItems = Map<String, DownloadedTrackRecord>.from(state.items)
      ..remove(videoId);
    final nextArt = Map<String, String>.from(state.offlineArtworkUrls)
      ..remove(videoId);
    state = state.copyWith(items: nextItems, offlineArtworkUrls: nextArt);
  }

  /// 保存済みの全楽曲を削除する。
  Future<void> clearAllDownloads() async {
    _clearedDuringLoad = true;
    _deletedDuringLoad.clear();
    for (final id in state.activeTasks.keys.toList(growable: false)) {
      cancelDownload(id);
    }
    await _store.clearAll();
    if (!ref.mounted) return;
    state = state.copyWith(
      items: const {},
      activeTasks: const {},
      offlineArtworkUrls: const {},
    );
  }

  void _pumpQueue() {
    while (_runningIds.length < _maxConcurrent && _pendingQueue.isNotEmpty) {
      var launchIdx = -1;
      for (var i = 0; i < _pendingQueue.length; i++) {
        final candidateId = _pendingQueue[i].videoId;
        if (!state.activeTasks.containsKey(candidateId) ||
            state.isDownloaded(candidateId)) {
          _pendingQueue.removeAt(i);
          i--;
          continue;
        }
        // キャンセル直後の旧タスクが終了するまでは同一 ID の新タスクを起動しない
        if (_runningIds.contains(candidateId)) {
          continue;
        }
        launchIdx = i;
        break;
      }
      if (launchIdx < 0) {
        break;
      }
      final next = _pendingQueue.removeAt(launchIdx);
      final id = next.videoId;
      _runningIds.add(id);
      unawaited(_runSingleDownload(next));
    }
  }

  void _updateTask(
    String videoId, {
    DownloadTaskStatus? status,
    double? progress,
    String? errorMessage,
  }) {
    if (!ref.mounted) return;
    final current = state.activeTasks[videoId];
    if (current == null) return;
    final nextTasks = Map<String, DownloadProgress>.from(state.activeTasks);
    nextTasks[videoId] = current.copyWith(
      status: status,
      progress: progress,
      errorMessage: errorMessage,
      clearError: errorMessage == null,
    );
    state = state.copyWith(activeTasks: nextTasks);
  }

  ({String url, String mimeType, Map<String, String> headers})?
  _selectDownloadTarget(YtmStreamInfo stream) {
    final String rawUrl;
    final String rawMime;
    if (stream.isHls) {
      final fb = stream.fallbackUrl?.trim();
      if (fb == null || fb.isEmpty) {
        return null;
      }
      rawUrl = fb;
      rawMime = 'audio/mp4';
    } else {
      rawUrl = stream.url.trim();
      rawMime = stream.mimeType;
    }
    if (rawUrl.isEmpty) return null;

    final resolvedUrl = YtmInnerTubeClient.resolvePlaybackUrl(
      rawUrl,
      isWeb: kIsWeb,
    );
    final cleanMime = rawMime.split(';').first.trim();
    final effectiveHeaders = kIsWeb ? const <String, String>{} : stream.headers;
    return (
      url: resolvedUrl,
      mimeType: cleanMime.isEmpty ? 'audio/mp4' : cleanMime,
      headers: effectiveHeaders,
    );
  }

  Future<void> _runSingleDownload(YtmTrack track) async {
    final id = track.videoId;
    final cancelToken = CancelToken();
    _cancelTokens[id] = cancelToken;

    try {
      _updateTask(id, status: DownloadTaskStatus.downloading, progress: 0.04);

      final stream = await _api.resolveAudioStream(
        id,
        cancelToken: cancelToken,
        track: track,
      );
      if (cancelToken.isCancelled || !ref.mounted) return;
      if (stream == null) {
        throw StateError('音声ストリームを取得できませんでした');
      }

      final target = _selectDownloadTarget(stream);
      if (target == null) {
        throw StateError('ダウンロード可能な音声形式が見つかりませんでした');
      }

      final audioResp = await _fetchBytes(
        target.url,
        headers: target.headers,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (cancelToken.isCancelled || !ref.mounted) return;
          if (total > 0) {
            final ratio = (received / total).clamp(0.0, 1.0);
            _updateTask(id, progress: 0.08 + ratio * 0.77);
          }
        },
      );
      if (cancelToken.isCancelled || !ref.mounted) return;
      if (audioResp.bytes.isEmpty) {
        throw StateError('音声データが空でした');
      }

      final audioMime = _normalizeAudioMime(
        audioResp.contentType,
        fallback: target.mimeType,
      );

      // ジャケット画像を取得（失敗しても音声保存は継続）
      _updateTask(id, progress: 0.87);
      Uint8List? artworkBytes;
      String? artworkMime;
      final artUrl = resolveSizedArtworkUrl(track.artworkUrl, targetSize: 544);
      if (artUrl != null && artUrl.isNotEmpty) {
        try {
          final artResp = await _fetchBytes(
            artUrl,
            headers: const {},
            cancelToken: cancelToken,
          );
          if (!cancelToken.isCancelled && artResp.bytes.isNotEmpty) {
            artworkBytes = artResp.bytes;
            artworkMime = _normalizeImageMime(artResp.contentType);
          }
        } catch (_) {
          // ジャケット取得失敗時はオンラインURLフォールバックに任せる
        }
      }
      if (cancelToken.isCancelled || !ref.mounted) return;

      // 同期歌詞も同時取得してオフライン保存（空結果・失敗は固定せず通常取得へ委ねる）
      _updateTask(id, progress: 0.93);
      LyricsFetchOutcome? lyricsOutcome;
      try {
        final fetched = await _lyricsRepository.getLyrics(
          track.toLyricsQuery(),
          cancelToken: cancelToken,
        );
        if (fetched.document.syncLevel != LyricsSyncLevel.none &&
            fetched.document.lines.isNotEmpty) {
          lyricsOutcome = fetched;
        }
      } catch (_) {}
      if (cancelToken.isCancelled || !ref.mounted) return;

      final resolvedDurationSec =
          (track.durationSeconds != null && track.durationSeconds! > 0)
          ? track.durationSeconds
          : (stream.effectiveDurationMs > 0
                ? (stream.effectiveDurationMs / 1000).round()
                : null);
      final savedTrack = track.copyWith(durationSeconds: resolvedDurationSec);
      final record = DownloadedTrackRecord(
        track: savedTrack,
        mimeType: audioMime,
        audioSizeBytes: audioResp.bytes.length,
        artworkSizeBytes: artworkBytes?.length ?? 0,
        artworkMimeType: artworkMime,
        hasLyrics: lyricsOutcome != null,
        downloadedAt: DateTime.now().toUtc(),
      );

      await _store.saveTrack(
        record: record,
        audioBytes: audioResp.bytes,
        artworkBytes: artworkBytes,
        lyricsOutcome: lyricsOutcome,
      );
      if (cancelToken.isCancelled) {
        try {
          await _store.deleteTrack(id);
        } catch (_) {}
        return;
      }
      if (!ref.mounted) return;

      final offlineArtUrl = artworkBytes != null
          ? await _store.resolveArtworkUrl(id)
          : null;
      if (cancelToken.isCancelled) {
        try {
          await _store.deleteTrack(id);
        } catch (_) {}
        return;
      }
      if (!ref.mounted) return;

      _deletedDuringLoad.remove(id);
      final nextItems = Map<String, DownloadedTrackRecord>.from(state.items)
        ..[id] = record;
      final nextTasks = Map<String, DownloadProgress>.from(state.activeTasks)
        ..remove(id);
      final nextArt = Map<String, String>.from(state.offlineArtworkUrls);
      if (offlineArtUrl != null && offlineArtUrl.isNotEmpty) {
        nextArt[id] = offlineArtUrl;
      }
      state = state.copyWith(
        items: nextItems,
        activeTasks: nextTasks,
        offlineArtworkUrls: nextArt,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || cancelToken.isCancelled) {
        return;
      }
      _updateTask(
        id,
        status: DownloadTaskStatus.failed,
        errorMessage: 'ダウンロード失敗: ${e.message ?? e.type.name}',
      );
    } catch (e) {
      if (cancelToken.isCancelled) return;
      _updateTask(id, status: DownloadTaskStatus.failed, errorMessage: '$e');
    } finally {
      if (identical(_cancelTokens[id], cancelToken)) {
        _cancelTokens.remove(id);
      }
      _runningIds.remove(id);
      _pumpQueue();
    }
  }

  String _normalizeAudioMime(String? header, {required String fallback}) {
    final cleaned = header?.split(';').first.trim().toLowerCase() ?? '';
    if (cleaned.startsWith('audio/')) {
      return cleaned;
    }
    final fb = fallback.split(';').first.trim().toLowerCase();
    return fb.startsWith('audio/') ? fb : 'audio/mp4';
  }

  String _normalizeImageMime(String? header) {
    final cleaned = header?.split(';').first.trim().toLowerCase() ?? '';
    if (cleaned.startsWith('image/')) {
      return cleaned;
    }
    return 'image/jpeg';
  }
}
