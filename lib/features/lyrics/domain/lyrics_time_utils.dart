import 'lyrics_models.dart';

/// 間奏（無歌唱区間）インジケータ表示用の区間情報。
class LyricsGapInfo {
  const LyricsGapInfo({
    required this.afterLineIndex,
    required this.startMs,
    required this.endMs,
    required this.progress,
  });

  /// 間奏直前の行インデックス（イントロ区間の場合は -1）。
  final int afterLineIndex;
  final int startMs;
  final int endMs;
  final double progress;

  int get durationMs => endMs - startMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsGapInfo &&
          runtimeType == other.runtimeType &&
          afterLineIndex == other.afterLineIndex &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          progress == other.progress;

  @override
  int get hashCode => Object.hash(afterLineIndex, startMs, endMs, progress);
}

/// 各種タイムスタンプ文字列をミリ秒整数へ正規化する。
///
/// 対応形式: `HH:MM:SS.mmm`, `MM:SS.mmm`, `MM:SS.xx`, `MM:SS.x`, `MM:SS`,
/// `SS.mmm`, `12.34s`, `1234ms`, `1.5m`, `0.5h`。
int? parseTimestampMs(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.startsWith('-')) {
    return null;
  }

  // 単位サフィックス付き表現（ms / s / m / h）
  final unitMatch = RegExp(
    r'^(\d+(?:\.\d+)?)\s*(ms|s|m|h)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (unitMatch != null) {
    final value = double.tryParse(unitMatch.group(1)!);
    if (value == null || value.isNaN || value.isInfinite) {
      return null;
    }
    final unit = unitMatch.group(2)!.toLowerCase();
    return switch (unit) {
      'ms' => value.round(),
      's' => (value * 1000).round(),
      'm' => (value * 60000).round(),
      'h' => (value * 3600000).round(),
      _ => null,
    };
  }

  // コロン区切り（HH:MM:SS(.frac) または MM:SS(.frac)）
  if (trimmed.contains(':')) {
    final parts = trimmed.split(':');
    if (parts.length < 2 || parts.length > 3) {
      return null;
    }
    final secPart = parts.last.replaceAll(',', '.');
    final sec = double.tryParse(secPart);
    if (sec == null || sec < 0 || sec.isNaN || sec.isInfinite) {
      return null;
    }

    var totalMinutes = 0;
    if (parts.length == 2) {
      final min = int.tryParse(parts[0]);
      if (min == null || min < 0) {
        return null;
      }
      totalMinutes = min;
    } else {
      final hour = int.tryParse(parts[0]);
      final min = int.tryParse(parts[1]);
      if (hour == null || min == null || hour < 0 || min < 0) {
        return null;
      }
      totalMinutes = hour * 60 + min;
    }
    return totalMinutes * 60000 + (sec * 1000).round();
  }

  // 裸の秒数表現（例: "42.5"）
  final plainSec = double.tryParse(trimmed.replaceAll(',', '.'));
  if (plainSec == null ||
      plainSec < 0 ||
      plainSec.isNaN ||
      plainSec.isInfinite) {
    return null;
  }
  return (plainSec * 1000).round();
}

/// ミリ秒を `m:ss` 形式にフォーマットする。
String formatDurationMs(int ms) {
  final safeMs = ms < 0 ? 0 : ms;
  final totalSeconds = safeMs ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// 指定時刻 `effectivePosMs` に対応するアクティブ行インデックスを二分探索で返す。
///
/// 該当行が存在しない場合（楽曲冒頭前または空リスト）は -1 を返す。
int findActiveLineIndex(List<LyricsLine> lines, int effectivePosMs) {
  if (lines.isEmpty || effectivePosMs < lines.first.startMs) {
    return -1;
  }

  var low = 0;
  var high = lines.length - 1;
  var result = -1;

  while (low <= high) {
    final mid = low + ((high - low) >> 1);
    if (lines[mid].startMs <= effectivePosMs) {
      result = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }

  return result;
}

/// 行の発声ウィンドウ `[startMs, endMs)` 内にいるか判定する（デュエット重複行対応）。
bool isLineInActiveWindow(LyricsLine line, int effectivePosMs) {
  if (line.endMs <= line.startMs) {
    return false;
  }
  return effectivePosMs >= line.startMs && effectivePosMs < line.endMs;
}

/// 長い間奏（無歌唱区間）内にいる場合、その区間と進行率を返す。
LyricsGapInfo? findActiveGap(
  List<LyricsLine> lines,
  int effectivePosMs, {
  int minGapMs = 4000,
}) {
  if (lines.isEmpty) {
    return null;
  }

  final firstStart = lines.first.startMs;
  if (effectivePosMs >= 0 &&
      effectivePosMs < firstStart &&
      firstStart >= minGapMs) {
    final progress = (effectivePosMs / firstStart).clamp(0.0, 1.0);
    return LyricsGapInfo(
      afterLineIndex: -1,
      startMs: 0,
      endMs: firstStart,
      progress: progress,
    );
  }

  final activeIdx = findActiveLineIndex(lines, effectivePosMs);
  if (activeIdx < 0 || activeIdx + 1 >= lines.length) {
    return null;
  }

  final current = lines[activeIdx];
  final next = lines[activeIdx + 1];
  if (current.endMs <= current.startMs) {
    return null;
  }

  final gapDuration = next.startMs - current.endMs;
  if (gapDuration >= minGapMs &&
      effectivePosMs >= current.endMs &&
      effectivePosMs < next.startMs) {
    final progress = ((effectivePosMs - current.endMs) / gapDuration).clamp(
      0.0,
      1.0,
    );
    return LyricsGapInfo(
      afterLineIndex: activeIdx,
      startMs: current.endMs,
      endMs: next.startMs,
      progress: progress,
    );
  }

  return null;
}
