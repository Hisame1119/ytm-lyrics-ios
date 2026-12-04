import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_time_utils.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/controllers/lyrics_sync_controller.dart';

void main() {
  final sampleLines = [
    const LyricsLine(
      index: 0,
      startMs: 5000,
      endMs: 9000,
      spans: [],
      text: 'Line 1',
    ),
    const LyricsLine(
      index: 1,
      startMs: 14000,
      endMs: 19000,
      spans: [],
      text: 'Line 2',
    ),
    const LyricsLine(
      index: 2,
      startMs: 18000,
      endMs: 22000,
      spans: [],
      text: 'Duet overlap line',
    ),
  ];

  group('Time & Sync utilities', () {
    test('parseTimestampMs normalizes supported formats', () {
      expect(parseTimestampMs('01:02:03.456'), 3723456);
      expect(parseTimestampMs('02:15.50'), 135500);
      expect(parseTimestampMs('00:03.5'), 3500);
      expect(parseTimestampMs('00:04'), 4000);
      expect(parseTimestampMs('12.34s'), 12340);
      expect(parseTimestampMs('850ms'), 850);
      expect(parseTimestampMs('1.5m'), 90000);
      expect(parseTimestampMs('-1.0s'), isNull);
      expect(parseTimestampMs('invalid'), isNull);
    });

    test('computeEffectivePositionMs applies positive and negative offset', () {
      expect(computeEffectivePositionMs(10000, 250), 10250);
      expect(computeEffectivePositionMs(10000, -400), 9600);
    });

    test('findActiveLineIndex and overlap window behave accurately', () {
      expect(findActiveLineIndex(sampleLines, 4999), -1);
      expect(findActiveLineIndex(sampleLines, 5000), 0);
      expect(findActiveLineIndex(sampleLines, 14000), 1);
      expect(findActiveLineIndex(sampleLines, 18500), 2);
      expect(isLineInActiveWindow(sampleLines[1], 18500), isTrue);
      expect(isLineInActiveWindow(sampleLines[0], 18500), isFalse);
    });

    test('findActiveGap detects intro and >=4s interlude gaps', () {
      final introGap = findActiveGap(sampleLines, 2500);
      expect(introGap, isNotNull);
      expect(introGap!.afterLineIndex, -1);
      expect(introGap.progress, closeTo(0.5, 0.001));

      final interludeGap = findActiveGap(sampleLines, 11500);
      expect(interludeGap, isNotNull);
      expect(interludeGap!.afterLineIndex, 0);
      expect(interludeGap.startMs, 9000);
      expect(interludeGap.endMs, 14000);
      expect(interludeGap.progress, closeTo(0.5, 0.001));

      expect(findActiveGap(sampleLines, 6000), isNull);
    });
  });

  group('LyricsScrollSyncTracker', () {
    test('pauses on manual scroll and auto-resumes after delay', () {
      final tracker = LyricsScrollSyncTracker(
        autoResumeDelay: const Duration(seconds: 4),
      );
      final t0 = DateTime(2026, 12, 5, 10, 0, 0);

      expect(tracker.updatePlaybackPosition(sampleLines, 5200), isTrue);
      expect(tracker.activeLineIndex, 0);
      expect(tracker.updatePlaybackPosition(sampleLines, 6000), isFalse);

      tracker.markUserScrolling(t0);
      expect(tracker.isUserScrolling, isTrue);
      expect(
        tracker.checkAutoResume(t0.add(const Duration(seconds: 3))),
        isFalse,
      );
      expect(tracker.isUserScrolling, isTrue);

      expect(
        tracker.checkAutoResume(t0.add(const Duration(seconds: 4))),
        isTrue,
      );
      expect(tracker.isUserScrolling, isFalse);
    });
  });
}
