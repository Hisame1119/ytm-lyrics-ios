import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/update_models.dart';

/// 最新版情報の取得先。iOS / Android 共通。
const String latestVersionUrl = 'https://kotone.hisameria.com/version.json';

/// ダウンロードボタンで開く配布ページ。
const String downloadPageUrl = 'https://kotone.hisameria.com/';

/// 更新内容の一覧ページ。
const String changelogUrl = 'https://kotone.hisameria.com/changelog';

/// 「二度と表示しない」を選んだビルド番号を記憶する SharedPreferences キー。
const String dismissedBuildKey = 'update_dismissed_build';

/// 前回起動時のビルド番号を記憶する SharedPreferences キー。
const String lastSeenBuildKey = 'update_last_seen_build';

/// `/version.json` の取得処理。テストでは差し替える。
typedef LatestVersionFetcher = Future<LatestVersion?> Function();

/// 起動時のアップデート確認。
///
/// 取得失敗・不正な応答はすべて null として扱い、呼び出し側は沈黙する。
class UpdateChecker {
  UpdateChecker({required Dio dio, LatestVersionFetcher? fetcher})
    : _fetcher = fetcher ?? (() => _fetch(dio));

  final LatestVersionFetcher _fetcher;

  static Future<LatestVersion?> _fetch(Dio dio) async {
    final response = await dio.get<Object?>(
      latestVersionUrl,
      options: Options(
        responseType: ResponseType.json,
        connectTimeout: const Duration(seconds: 5),
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    );
    return LatestVersion.tryParse(response.data);
  }

  /// 通知すべき最新版があれば返す。なければ null。
  /// 取得失敗（オフライン・503 等）も null として扱う。
  Future<LatestVersion?> check({required int currentBuildNumber}) async {
    final LatestVersion? latest;
    try {
      latest = await _fetcher();
    } catch (_) {
      return null;
    }
    if (latest == null) return null;
    int? dismissed;
    try {
      final prefs = await SharedPreferences.getInstance();
      try {
        dismissed = prefs.getInt(dismissedBuildKey);
      } catch (_) {
        // 型破損した記録は削除して自己修復する。
        await prefs.remove(dismissedBuildKey);
      }
    } catch (_) {
      return null;
    }
    final notify = shouldNotifyUpdate(
      currentBuildNumber: currentBuildNumber,
      latestBuildNumber: latest.buildNumber,
      dismissedBuildNumber: dismissed,
    );
    return notify ? latest : null;
  }

  /// 「このバージョンでは二度と表示しない」を選んだビルド番号を記憶する。
  Future<void> recordDismissed(int buildNumber) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(dismissedBuildKey, buildNumber);
  }

  /// 更新報告ポップアップを出すべきか判定し、現在ビルドを記録する。
  ///
  /// ローカル比較のみで完結し、ネットワーク成否に依存しない。
  /// 前回記録があり現在が大きい場合のみ true。記録は表示前に済ませるため、
  /// 表示中に終了しても再表示しない。初回インストール（記録なし）と
  /// ダウングレード時は false で、現在値へ同期するだけ。
  Future<bool> consumeUpdateReport({required int currentBuildNumber}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      int? lastSeen;
      try {
        lastSeen = prefs.getInt(lastSeenBuildKey);
      } catch (_) {
        // 型破損した記録は削除して自己修復する（初回扱いになる）。
        await prefs.remove(lastSeenBuildKey);
      }
      if (lastSeen != currentBuildNumber) {
        await prefs.setInt(lastSeenBuildKey, currentBuildNumber);
      }
      return lastSeen != null && currentBuildNumber > lastSeen;
    } catch (_) {
      return false;
    }
  }
}
