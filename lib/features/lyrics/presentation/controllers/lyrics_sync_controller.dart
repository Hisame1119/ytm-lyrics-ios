import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_time_utils.dart';

/// 再生時刻（ms）と曲別オフセット（ms）から同期評価時刻を算出する。
int computeEffectivePositionMs(int playbackPosMs, int offsetMs) {
  return playbackPosMs + offsetMs;
}

/// 歌詞の同期追従・手動スクロール一時停止・自動復帰を管理する純粋ロジック。
class LyricsScrollSyncTracker {
  LyricsScrollSyncTracker({this.autoResumeDelay = const Duration(seconds: 4)});

  final Duration autoResumeDelay;

  int activeLineIndex = -1;
  bool isUserScrolling = false;
  DateTime? lastUserScrollAt;

  /// 再生位置を更新し、アクティブ行が変化した場合 true を返す。
  bool updatePlaybackPosition(List<LyricsLine> lines, int effectivePosMs) {
    final nextIndex = findActiveLineIndex(lines, effectivePosMs);
    if (nextIndex == activeLineIndex) {
      return false;
    }
    activeLineIndex = nextIndex;
    return true;
  }

  /// ユーザーの手動スクロール開始・継続を記録し、自動追従を一時停止する。
  void markUserScrolling(DateTime now) {
    isUserScrolling = true;
    lastUserScrollAt = now;
  }

  /// 手動で「同期に戻る」を実行するか、無操作時間経過で自動追従を再開する。
  void resumeAutoScroll() {
    isUserScrolling = false;
    lastUserScrollAt = null;
  }

  /// 無操作時間が [autoResumeDelay] を超えていれば自動再開し true を返す。
  bool checkAutoResume(DateTime now) {
    if (!isUserScrolling || lastUserScrollAt == null) {
      return false;
    }
    if (now.difference(lastUserScrollAt!) >= autoResumeDelay) {
      resumeAutoScroll();
      return true;
    }
    return false;
  }

  void reset() {
    activeLineIndex = -1;
    isUserScrolling = false;
    lastUserScrollAt = null;
  }
}
