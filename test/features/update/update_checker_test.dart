import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/features/update/data/update_checker.dart';
import 'package:ytm_lyrics_ios/features/update/domain/update_models.dart';

void main() {
  group('LatestVersion.tryParse', () {
    test('正常な JSON を読める', () {
      final latest = LatestVersion.tryParse({
        'version': '0.1.39',
        'buildNumber': 39,
        'commitTitle': 'feat: something',
        'updatedAt': '2026-12-11T04:25:06Z',
      });
      expect(latest?.version, '0.1.39');
      expect(latest?.buildNumber, 39);
      expect(latest?.commitTitle, 'feat: something');
    });

    test('commitTitle がなくても読める', () {
      final latest = LatestVersion.tryParse({
        'version': '0.1.39',
        'buildNumber': 39,
      });
      expect(latest?.commitTitle, '');
    });

    test('不正な JSON は null', () {
      expect(LatestVersion.tryParse(null), isNull);
      expect(LatestVersion.tryParse('0.1.39'), isNull);
      expect(LatestVersion.tryParse({'buildNumber': 39}), isNull);
      expect(LatestVersion.tryParse({'version': '0.1.39'}), isNull);
      expect(
        LatestVersion.tryParse({'version': '0.1.39', 'buildNumber': '39'}),
        isNull,
      );
      expect(
        LatestVersion.tryParse({'version': '', 'buildNumber': 39}),
        isNull,
      );
      expect(
        LatestVersion.tryParse({'version': '0.1.39', 'buildNumber': 0}),
        isNull,
      );
    });
  });

  group('shouldNotifyUpdate', () {
    test('新しいビルドで通知する', () {
      expect(
        shouldNotifyUpdate(
          currentBuildNumber: 38,
          latestBuildNumber: 39,
          dismissedBuildNumber: null,
        ),
        isTrue,
      );
    });

    test('同じ・古いビルドでは通知しない', () {
      expect(
        shouldNotifyUpdate(
          currentBuildNumber: 39,
          latestBuildNumber: 39,
          dismissedBuildNumber: null,
        ),
        isFalse,
      );
      expect(
        shouldNotifyUpdate(
          currentBuildNumber: 40,
          latestBuildNumber: 39,
          dismissedBuildNumber: null,
        ),
        isFalse,
      );
    });

    test('閉じたビルドでは再通知せず、さらに新しいビルドで通知する', () {
      expect(
        shouldNotifyUpdate(
          currentBuildNumber: 38,
          latestBuildNumber: 39,
          dismissedBuildNumber: 39,
        ),
        isFalse,
      );
      expect(
        shouldNotifyUpdate(
          currentBuildNumber: 38,
          latestBuildNumber: 40,
          dismissedBuildNumber: 39,
        ),
        isTrue,
      );
    });
  });

  group('UpdateChecker', () {
    UpdateChecker checkerReturning(LatestVersion? latest) {
      return UpdateChecker(dio: Dio(), fetcher: () async => latest);
    }

    const latest39 = LatestVersion(
      version: '0.1.39',
      buildNumber: 39,
      commitTitle: 'feat: something',
    );

    test('新しいビルドがあれば返す', () async {
      SharedPreferences.setMockInitialValues({});
      final result = await checkerReturning(latest39)
          .check(currentBuildNumber: 38);
      expect(result?.buildNumber, 39);
    });

    test('取得失敗（null）では返さない', () async {
      SharedPreferences.setMockInitialValues({});
      final result = await checkerReturning(null).check(currentBuildNumber: 38);
      expect(result, isNull);
    });

    test('取得が例外を投げても null を返す', () async {
      SharedPreferences.setMockInitialValues({});
      final checker = UpdateChecker(
        dio: Dio(),
        fetcher: () async => throw Exception('offline'),
      );
      final result = await checker.check(currentBuildNumber: 38);
      expect(result, isNull);
    });

    test('閉じたことを記録すると同じビルドでは返さない', () async {
      SharedPreferences.setMockInitialValues({});
      final checker = checkerReturning(latest39);
      await checker.recordDismissed(39);
      final result = await checker.check(currentBuildNumber: 38);
      expect(result, isNull);
    });
  });
}
